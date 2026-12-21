require "./support/minitest_helper"

describe "NSS group lookups" do
  it "maps a valid group line and comma-separated members" do
    reset_script
    respond("getgrnam", "staff:x:2000:alice,bob,carol", arg: "staff")

    result = getgrnam("staff")

    assert_equal NSS_STATUS_SUCCESS, result.status
    assert_equal 0, result.errno
    assert_equal "staff", result.name
    assert_equal "x", result.passwd
    assert_equal 2000_u32, result.gid
    assert_equal ["alice", "bob", "carol"], result.members
    assert result.pointers_in_buffer?
    assert_equal [{"getgrnam", "staff"}], invocations
  end

  it "accepts a group with only three fields and no members" do
    reset_script
    respond("getgrnam", "nogroup:x:3000", arg: "nogroup")

    result = getgrnam("nogroup")

    assert_equal NSS_STATUS_SUCCESS, result.status
    assert_equal "nogroup", result.name
    assert_equal 3000_u32, result.gid
    assert_empty result.members
    assert result.pointers_in_buffer?
  end

  it "accepts an empty members field" do
    reset_script
    respond("getgrnam", "empty:x:3001:", arg: "empty")

    result = getgrnam("empty")

    assert_equal NSS_STATUS_SUCCESS, result.status
    assert_empty result.members
  end

  it "skips empty entries between commas" do
    reset_script
    respond("getgrnam", "segs:x:3002:alice,,bob,", arg: "segs")

    result = getgrnam("segs")

    assert_equal NSS_STATUS_SUCCESS, result.status
    assert_equal ["alice", "bob"], result.members
  end

  it "aligns the member pointer array after odd-length strings" do
    reset_script
    respond("getgrnam", "team:x:3003:alice", arg: "team")

    result = getgrnam("team")

    assert_equal NSS_STATUS_SUCCESS, result.status
    assert_equal ["alice"], result.members
    assert result.pointers_in_buffer?
  end

  it "returns unavailable for a line with fewer than three fields" do
    reset_script
    respond("getgrnam", "bad:x", arg: "bad")

    result = getgrnam("bad")

    assert_equal NSS_STATUS_UNAVAIL, result.status
  end

  it "returns unavailable and sets ENOENT for an invalid gid" do
    reset_script
    respond("getgrnam", "bad:x:notnum:alice", arg: "bad")

    result = getgrnam("bad")

    assert_equal NSS_STATUS_UNAVAIL, result.status
    assert_equal LibC::ENOENT, result.errno
  end

  it "returns try again with ERANGE when the name does not fit" do
    reset_script
    respond("getgrnam", "grp:x:1:", arg: "grp")

    result = getgrnam("grp", buflen: 2)

    assert_equal NSS_STATUS_TRYAGAIN, result.status
    assert_equal LibC::ERANGE, result.errno
  end

  it "returns try again with ERANGE when the passwd field does not fit" do
    reset_script
    respond("getgrnam", "grp:x:1:", arg: "grp")

    result = getgrnam("grp", buflen: 4)

    assert_equal NSS_STATUS_TRYAGAIN, result.status
    assert_equal LibC::ERANGE, result.errno
  end

  it "returns try again with ERANGE when alignment does not fit" do
    reset_script
    respond("getgrnam", "g:x:1:", arg: "g")

    result = getgrnam("g", buflen: 4)

    assert_equal NSS_STATUS_TRYAGAIN, result.status
    assert_equal LibC::ERANGE, result.errno
  end

  it "returns try again with ERANGE when the member pointer array does not fit" do
    reset_script
    respond("getgrnam", "g:p:1:a,b", arg: "g")

    result = getgrnam("g", buflen: 20)

    assert_equal NSS_STATUS_TRYAGAIN, result.status
    assert_equal LibC::ERANGE, result.errno
  end

  it "returns try again with ERANGE when member strings do not fit" do
    reset_script
    respond("getgrnam", "g:p:1:alpha,beta", arg: "g")

    result = getgrnam("g", buflen: 37)

    assert_equal NSS_STATUS_TRYAGAIN, result.status
    assert_equal LibC::ERANGE, result.errno
  end

  it "succeeds when the buffer exactly fits the aligned array and members" do
    reset_script
    respond("getgrnam", "g:p:1:alpha,beta", arg: "g")

    result = getgrnam("g", buflen: 43)

    assert_equal NSS_STATUS_SUCCESS, result.status
    assert_equal ["alpha", "beta"], result.members
    assert result.pointers_in_buffer?
  end

  it "passes the gid in decimal to getgrgid" do
    reset_script
    respond("getgrgid", "staff:x:2000:alice", arg: "2000")

    result = getgrgid(2000_u32)

    assert_equal NSS_STATUS_SUCCESS, result.status
    assert_equal "staff", result.name
    assert_equal ["alice"], result.members
    assert_equal [{"getgrgid", "2000"}], invocations
  end

  it "propagates not found from getgrnam and getgrgid" do
    reset_script
    respond("getgrnam", "missing", status: 1, arg: "missing")
    respond("getgrgid", "", status: 0, arg: "404")

    assert_equal NSS_STATUS_NOTFOUND, getgrnam("missing").status
    assert_equal NSS_STATUS_NOTFOUND, getgrgid(404_u32).status
  end
end
