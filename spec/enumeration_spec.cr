require "./support/minitest_helper"

describe "NSS enumeration" do
  it "enumerates passwd entries by index and resets on setpwent" do
    reset_script
    respond("getpwent", "zero:x:0:0:Zero:/zero:/bin/sh", arg: "0")
    respond("getpwent", "one:x:1:1:One:/one:/bin/sh", arg: "1")

    assert_equal NSS_STATUS_SUCCESS, _nss_exec_setpwent(0)

    first = getpwent
    second = getpwent
    third = getpwent

    assert_equal NSS_STATUS_SUCCESS, first.status
    assert_equal "zero", first.name
    assert_equal NSS_STATUS_SUCCESS, second.status
    assert_equal "one", second.name
    assert_equal NSS_STATUS_NOTFOUND, third.status
    assert_equal [{"setpwent", ""}, {"getpwent", "0"}, {"getpwent", "1"}, {"getpwent", "2"}], invocations

    assert_equal NSS_STATUS_SUCCESS, _nss_exec_setpwent(1)
    again = getpwent
    assert_equal NSS_STATUS_SUCCESS, again.status
    assert_equal "zero", again.name
  end

  it "resets the passwd index on endpwent" do
    reset_script
    respond("getpwent", "zero:x:0:0:Zero:/zero:/bin/sh", arg: "0")
    respond("getpwent", "one:x:1:1:One:/one:/bin/sh", arg: "1")
    _nss_exec_setpwent(0)
    getpwent
    getpwent

    assert_equal NSS_STATUS_SUCCESS, _nss_exec_endpwent

    reset_script
    respond("getpwent", "zero:x:0:0:Zero:/zero:/bin/sh", arg: "0")
    again = getpwent
    assert_equal NSS_STATUS_SUCCESS, again.status
    assert_equal "zero", again.name
    assert_equal [{"getpwent", "0"}], invocations
  end

  it "does not advance the passwd index when parsing fails" do
    reset_script
    respond("getpwent", "bad:x:notnum:0:Bad:/bad:/bin/sh", arg: "0")
    _nss_exec_setpwent(0)

    failed = getpwent
    assert_equal NSS_STATUS_UNAVAIL, failed.status

    reset_script
    respond("getpwent", "zero:x:0:0:Zero:/zero:/bin/sh", arg: "0")
    retried = getpwent
    assert_equal NSS_STATUS_SUCCESS, retried.status
    assert_equal "zero", retried.name
    assert_equal [{"getpwent", "0"}], invocations
  end

  it "does not advance the passwd index when the caller buffer is too small" do
    reset_script
    respond("getpwent", "zero:x:0:0:Zero:/zero:/bin/sh", arg: "0")
    _nss_exec_setpwent(0)

    failed = getpwent(buflen: 2)
    assert_equal NSS_STATUS_TRYAGAIN, failed.status
    assert_equal LibC::ERANGE, failed.errno

    retried = getpwent
    assert_equal NSS_STATUS_SUCCESS, retried.status
    assert_equal "zero", retried.name
    assert_equal [{"setpwent", ""}, {"getpwent", "0"}, {"getpwent", "0"}], invocations
  end

  it "returns not found for empty passwd output and still advances only on success" do
    reset_script
    respond("getpwent", "", status: 0, arg: "0")
    _nss_exec_setpwent(0)

    assert_equal NSS_STATUS_NOTFOUND, getpwent.status
  end

  it "enumerates groups by index and resets on setgrent and endgrent" do
    reset_script
    respond("getgrent", "first:x:10:a", arg: "0")
    respond("getgrent", "second:x:20:b,c", arg: "1")

    assert_equal NSS_STATUS_SUCCESS, _nss_exec_setgrent(0)
    first = getgrent
    second = getgrent
    third = getgrent

    assert_equal NSS_STATUS_SUCCESS, first.status
    assert_equal "first", first.name
    assert_equal NSS_STATUS_SUCCESS, second.status
    assert_equal ["b", "c"], second.members
    assert_equal NSS_STATUS_NOTFOUND, third.status
    assert_equal [{"setgrent", ""}, {"getgrent", "0"}, {"getgrent", "1"}, {"getgrent", "2"}], invocations

    respond("getgrent", "first:x:10:a", arg: "0")
    assert_equal NSS_STATUS_SUCCESS, _nss_exec_endgrent
    assert_equal "first", getgrent.name
  end

  it "enumerates shadow entries by index and resets on setspent and endspent" do
    reset_script
    respond("getspent", "first:pw:1:2:3:4:5:6:7", arg: "0")
    respond("getspent", "second:pw:2:3:4:5:6:7:8", arg: "1")

    assert_equal NSS_STATUS_SUCCESS, _nss_exec_setspent(0)
    first = getspent
    second = getspent
    third = getspent

    assert_equal NSS_STATUS_SUCCESS, first.status
    assert_equal "first", first.name
    assert_equal NSS_STATUS_SUCCESS, second.status
    assert_equal 8_u64, second.flag
    assert_equal NSS_STATUS_NOTFOUND, third.status
    assert_equal [{"setspent", ""}, {"getspent", "0"}, {"getspent", "1"}, {"getspent", "2"}], invocations

    respond("getspent", "first:pw:1:2:3:4:5:6:7", arg: "0")
    assert_equal NSS_STATUS_SUCCESS, _nss_exec_endspent
    assert_equal "first", getspent.name
  end

  it "returns success from set/end calls even when the helper fails" do
    reset_script
    respond("setpwent", "", status: 2)
    respond("endpwent", "", status: 3)
    respond("setgrent", "", status: 2)
    respond("endgrent", "", status: 3)
    respond("setspent", "", status: 2)
    respond("endspent", "", status: 3)

    assert_equal NSS_STATUS_SUCCESS, _nss_exec_setpwent(0)
    assert_equal NSS_STATUS_SUCCESS, _nss_exec_endpwent
    assert_equal NSS_STATUS_SUCCESS, _nss_exec_setgrent(0)
    assert_equal NSS_STATUS_SUCCESS, _nss_exec_endgrent
    assert_equal NSS_STATUS_SUCCESS, _nss_exec_setspent(0)
    assert_equal NSS_STATUS_SUCCESS, _nss_exec_endspent
  end
end
