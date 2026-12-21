require "./support/minitest_helper"

describe "NSS passwd lookups" do
  it "maps a valid passwd line into the caller result and buffer" do
    reset_script
    respond("getpwnam", "alice:x:1001:1002:Alice A:/home/alice:/bin/bash", arg: "alice")

    result = getpwnam("alice")

    assert_equal NSS_STATUS_SUCCESS, result.status
    assert_equal 0, result.errno
    assert_equal "alice", result.name
    assert_equal "x", result.passwd
    assert_equal 1001_u32, result.uid
    assert_equal 1002_u32, result.gid
    assert_equal "Alice A", result.gecos
    assert_equal "/home/alice", result.dir
    assert_equal "/bin/bash", result.shell
    assert result.pointers_in_buffer?
    assert_equal [{"getpwnam", "alice"}], invocations
  end

  it "accepts empty fields including an empty trailing shell" do
    reset_script
    respond("getpwnam", "carol:x:5:6:Carol:/home/carol:", arg: "carol")

    result = getpwnam("carol")

    assert_equal NSS_STATUS_SUCCESS, result.status
    assert_equal "carol", result.name
    assert_equal "x", result.passwd
    assert_equal 5_u32, result.uid
    assert_equal 6_u32, result.gid
    assert_equal "Carol", result.gecos
    assert_equal "/home/carol", result.dir
    assert_equal "", result.shell
  end

  it "accepts all empty optional fields" do
    reset_script
    respond("getpwnam", "min:x:0:0:::", arg: "min")

    result = getpwnam("min")

    assert_equal NSS_STATUS_SUCCESS, result.status
    assert_equal "min", result.name
    assert_equal 0_u32, result.uid
    assert_equal 0_u32, result.gid
    assert_equal "x", result.passwd
    assert_equal "", result.gecos
    assert_equal "", result.dir
    assert_equal "", result.shell
  end

  it "ignores fields beyond the seven passwd fields" do
    reset_script
    respond("getpwnam", "extra:x:7:8:Extra:/home/extra:/bin/zsh:ignored:more", arg: "extra")

    result = getpwnam("extra")

    assert_equal NSS_STATUS_SUCCESS, result.status
    assert_equal "extra", result.name
    assert_equal "/bin/zsh", result.shell
  end

  it "returns unavailable for a line with fewer than seven fields" do
    reset_script
    respond("getpwnam", "short:x:1:2:Short:/home/short", arg: "short")

    result = getpwnam("short")

    assert_equal NSS_STATUS_UNAVAIL, result.status
  end

  it "returns unavailable and sets ENOENT for an invalid uid" do
    reset_script
    respond("getpwnam", "bad:x:abc:100:Bad:/home/bad:/bin/sh", arg: "bad")

    result = getpwnam("bad")

    assert_equal NSS_STATUS_UNAVAIL, result.status
    assert_equal LibC::ENOENT, result.errno
  end

  it "returns unavailable and sets ENOENT for an empty uid" do
    reset_script
    respond("getpwnam", "bad:x::100:Bad:/home/bad:/bin/sh", arg: "bad")

    result = getpwnam("bad")

    assert_equal NSS_STATUS_UNAVAIL, result.status
    assert_equal LibC::ENOENT, result.errno
  end

  it "returns unavailable and sets ENOENT for a uid above UInt32::MAX" do
    reset_script
    respond("getpwnam", "bad:x:4294967296:100:Bad:/home/bad:/bin/sh", arg: "bad")

    result = getpwnam("bad")

    assert_equal NSS_STATUS_UNAVAIL, result.status
    assert_equal LibC::ENOENT, result.errno
  end

  it "returns unavailable and sets ENOENT for a negative gid" do
    reset_script
    respond("getpwnam", "bad:x:100:-1:Bad:/home/bad:/bin/sh", arg: "bad")

    result = getpwnam("bad")

    assert_equal NSS_STATUS_UNAVAIL, result.status
    assert_equal LibC::ENOENT, result.errno
  end

  it "returns try again with ERANGE when the caller buffer is too small" do
    reset_script
    respond("getpwnam", "u:p:1:2:g:d:s", arg: "u")

    result = getpwnam("u", buflen: 9)

    assert_equal NSS_STATUS_TRYAGAIN, result.status
    assert_equal LibC::ERANGE, result.errno
  end

  it "succeeds when the caller buffer is exactly the required size" do
    reset_script
    respond("getpwnam", "u:p:1:2:g:d:s", arg: "u")

    result = getpwnam("u", buflen: 10)

    assert_equal NSS_STATUS_SUCCESS, result.status
    assert result.pointers_in_buffer?
  end

  it "strips trailing CR and LF from script output" do
    reset_script
    respond("getpwnam", "eve:x:3:4:Eve:/home/eve:/bin/sh\r\n", arg: "eve")

    result = getpwnam("eve")

    assert_equal NSS_STATUS_SUCCESS, result.status
    assert_equal "/bin/sh", result.shell
  end

  it "passes the uid in decimal to getpwuid" do
    reset_script
    respond("getpwuid", "root:x:0:0:root:/root:/bin/bash", arg: "0")

    result = getpwuid(0_u32)

    assert_equal NSS_STATUS_SUCCESS, result.status
    assert_equal "root", result.name
    assert_equal [{"getpwuid", "0"}], invocations
  end

  it "formats the maximum UInt32 uid without overflow" do
    reset_script
    respond("getpwuid", "max:x:4294967295:4294967295:Max:/tmp:/bin/sh", arg: "4294967295")

    result = getpwuid(UInt32::MAX)

    assert_equal NSS_STATUS_SUCCESS, result.status
    assert_equal 4294967295_u32, result.uid
    assert_equal [{"getpwuid", "4294967295"}], invocations
  end

  it "returns not found when the script exits 1" do
    reset_script
    respond("getpwnam", "missing", status: 1, arg: "missing")

    result = getpwnam("missing")

    assert_equal NSS_STATUS_NOTFOUND, result.status
  end

  it "returns not found when the script exits 0 with empty output" do
    reset_script
    respond("getpwnam", "", status: 0, arg: "missing")

    result = getpwnam("missing")

    assert_equal NSS_STATUS_NOTFOUND, result.status
  end

  it "returns need-more-time when the script exits 2" do
    reset_script
    respond("getpwnam", "", status: 2, arg: "retry")

    result = getpwnam("retry")

    assert_equal NSS_STATUS_TRYAGAIN, result.status
  end

  it "returns unavailable when the script uses another exit code" do
    reset_script
    respond("getpwnam", "", status: 3, arg: "broken")

    result = getpwnam("broken")

    assert_equal NSS_STATUS_UNAVAIL, result.status
  end
end
