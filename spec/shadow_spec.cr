require "./support/minitest_helper"

describe "NSS shadow lookups" do
  it "maps a valid shadow line into all spwd fields" do
    reset_script
    respond("getspnam", "root:$6$hash:19000:0:99999:7:30:20000:1", arg: "root")

    result = getspnam("root")

    assert_equal NSS_STATUS_SUCCESS, result.status
    assert_equal 0, result.errno
    assert_equal "root", result.name
    assert_equal "$6$hash", result.passwd
    assert_equal 19000_i64, result.lstchg
    assert_equal 0_i64, result.min
    assert_equal 99999_i64, result.max
    assert_equal 7_i64, result.warn
    assert_equal 30_i64, result.inact
    assert_equal 20000_i64, result.expire
    assert_equal 1_u64, result.flag
    assert result.pointers_in_buffer?
    assert_equal [{"getspnam", "root"}], invocations
  end

  it "uses -1 defaults for empty numeric fields and 0 for an empty flag" do
    reset_script
    respond("getspnam", "user:hash:::::::", arg: "user")

    result = getspnam("user")

    assert_equal NSS_STATUS_SUCCESS, result.status
    assert_equal "user", result.name
    assert_equal "hash", result.passwd
    assert_equal -1_i64, result.lstchg
    assert_equal -1_i64, result.min
    assert_equal -1_i64, result.max
    assert_equal -1_i64, result.warn
    assert_equal -1_i64, result.inact
    assert_equal -1_i64, result.expire
    assert_equal 0_u64, result.flag
  end

  it "accepts a minimal two-field shadow line" do
    reset_script
    respond("getspnam", "minimal:pw", arg: "minimal")

    result = getspnam("minimal")

    assert_equal NSS_STATUS_SUCCESS, result.status
    assert_equal "minimal", result.name
    assert_equal "pw", result.passwd
    assert_equal -1_i64, result.lstchg
    assert_equal -1_i64, result.expire
    assert_equal 0_u64, result.flag
  end

  it "accepts an empty passwd field" do
    reset_script
    respond("getspnam", "empty:", arg: "empty")

    result = getspnam("empty")

    assert_equal NSS_STATUS_SUCCESS, result.status
    assert_equal "empty", result.name
    assert_equal "", result.passwd
  end

  it "returns unavailable for a line with fewer than two fields" do
    reset_script
    respond("getspnam", "onlyname", arg: "onlyname")

    result = getspnam("onlyname")

    assert_equal NSS_STATUS_UNAVAIL, result.status
  end

  it "parses negative values and defaults invalid numeric fields" do
    reset_script
    respond("getspnam", "u:p:abc::-5:notnum:12:xyz:77", arg: "u")

    result = getspnam("u")

    assert_equal NSS_STATUS_SUCCESS, result.status
    assert_equal -1_i64, result.lstchg
    assert_equal -1_i64, result.min
    assert_equal -5_i64, result.max
    assert_equal -1_i64, result.warn
    assert_equal 12_i64, result.inact
    assert_equal -1_i64, result.expire
    assert_equal 77_u64, result.flag
  end

  it "returns try again with ERANGE when the buffer cannot hold name and passwd" do
    reset_script
    respond("getspnam", "user:pw:1:2:3:4:5:6:7", arg: "user")

    result = getspnam("user", buflen: 4)

    assert_equal NSS_STATUS_TRYAGAIN, result.status
    assert_equal LibC::ERANGE, result.errno
  end

  it "returns try again with ERANGE when only the passwd field overflows" do
    reset_script
    respond("getspnam", "user:pw:1:2:3:4:5:6:7", arg: "user")

    result = getspnam("user", buflen: 5)

    assert_equal NSS_STATUS_TRYAGAIN, result.status
    assert_equal LibC::ERANGE, result.errno
  end

  it "propagates not found and try-again statuses from getspnam" do
    reset_script
    respond("getspnam", "", status: 1, arg: "missing")
    respond("getspnam", "", status: 2, arg: "retry")

    assert_equal NSS_STATUS_NOTFOUND, getspnam("missing").status
    assert_equal NSS_STATUS_TRYAGAIN, getspnam("retry").status
  end
end
