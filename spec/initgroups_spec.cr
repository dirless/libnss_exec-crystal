require "./support/minitest_helper"

describe "NSS initgroups" do
  it "returns space-separated gids from the helper" do
    reset_script
    respond("initgroups", "42", arg: "alice")

    result = initgroups("alice", 1000_u32)

    assert_equal NSS_STATUS_SUCCESS, result.status
    assert_equal 0, result.errno
    assert_equal [42_u32], result.groups
    assert_equal 1_i64, result.start
    assert_equal [{"initgroups", "alice"}], invocations
  end

  it "parses multiple gids and extra whitespace" do
    reset_script
    respond("initgroups", "  10   20 30  ", arg: "alice")

    result = initgroups("alice", 1000_u32)

    assert_equal NSS_STATUS_SUCCESS, result.status
    assert_equal [10_u32, 20_u32, 30_u32], result.groups
  end

  it "skips the primary group" do
    reset_script
    respond("initgroups", "10 20 30", arg: "alice")

    result = initgroups("alice", 20_u32)

    assert_equal NSS_STATUS_SUCCESS, result.status
    assert_equal [10_u32, 30_u32], result.groups
  end

  it "skips overflowing gid tokens" do
    reset_script
    respond("initgroups", "999999999999999999999 42", arg: "alice")

    result = initgroups("alice", 1000_u32)

    assert_equal NSS_STATUS_SUCCESS, result.status
    assert_equal [42_u32], result.groups
  end

  it "returns success with no groups for empty or whitespace-only output" do
    reset_script
    respond("initgroups", "", arg: "alice")
    assert_equal NSS_STATUS_SUCCESS, initgroups("alice", 1000_u32).status
    assert_empty initgroups("alice", 1000_u32).groups

    reset_script
    respond("initgroups", "   ", arg: "alice")
    result = initgroups("alice", 1000_u32)
    assert_equal NSS_STATUS_SUCCESS, result.status
    assert_empty result.groups
  end

  it "treats helper failures as no supplementary groups" do
    reset_script
    respond("initgroups", "", status: 2, arg: "alice")
    assert_equal NSS_STATUS_SUCCESS, initgroups("alice", 1000_u32).status

    reset_script
    respond("initgroups", "", status: 3, arg: "alice")
    assert_equal NSS_STATUS_SUCCESS, initgroups("alice", 1000_u32).status
  end

  it "honors the limit" do
    reset_script
    respond("initgroups", "10 20 30 40", arg: "alice")

    result = initgroups("alice", 1000_u32, limit: 2_i64)

    assert_equal NSS_STATUS_SUCCESS, result.status
    assert_equal [10_u32, 20_u32], result.groups
    assert_equal 2_i64, result.start
  end

  it "adds nothing when the initial start is already at the limit" do
    reset_script
    respond("initgroups", "20 30", arg: "alice")

    result = initgroups("alice", 1000_u32, initial: [10_u32], limit: 1_i64)

    assert_equal NSS_STATUS_SUCCESS, result.status
    assert_equal [10_u32], result.groups
  end

  it "preserves existing groups within the provided capacity" do
    reset_script
    respond("initgroups", "30 40", arg: "alice")

    result = initgroups("alice", 1000_u32, initial: [10_u32, 20_u32], capacity: 4_i64)

    assert_equal NSS_STATUS_SUCCESS, result.status
    assert_equal [10_u32, 20_u32, 30_u32, 40_u32], result.groups
    assert_equal 4_i64, result.size
  end

  it "grows the group array twice when needed" do
    reset_script
    gids = (1..20).to_a.join(" ")
    respond("initgroups", gids, arg: "alice")

    result = initgroups("alice", 1000_u32)

    assert_equal NSS_STATUS_SUCCESS, result.status
    assert_equal (1_u32..20_u32).to_a, result.groups
    assert_equal 32_i64, result.size
  end
end
