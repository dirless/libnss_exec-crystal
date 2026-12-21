require "./support/minitest_helper"

describe "NSS script execution" do
  it "passes arguments directly to execve without shell interpretation" do
    reset_script
    tricky = "a b;echo injected"

    result = getpwnam(tricky)

    assert_equal NSS_STATUS_NOTFOUND, result.status
    assert_equal [{"getpwnam", tricky}], invocations
  end

  it "caches the NSS_EXEC_SCRIPT path after the first call" do
    reset_script
    respond("getpwnam", "first:x:1:1:First:/first:/bin/sh", arg: "first")
    respond("getpwnam", "second:x:2:2:Second:/second:/bin/sh", arg: "second")

    assert_equal NSS_STATUS_SUCCESS, getpwnam("first").status

    begin
      ENV["NSS_EXEC_SCRIPT"] = "/nonexistent/nss_exec"
      result = getpwnam("second")
      assert_equal NSS_STATUS_SUCCESS, result.status
      assert_equal "second", result.name
    ensure
      ENV["NSS_EXEC_SCRIPT"] = LibNssExecSpec::SCRIPT
    end
  end

  it "returns unavailable when the script is not executable" do
    reset_script
    respond("getpwnam", "alice:x:1:1:Alice:/alice:/bin/sh", arg: "alice")
    File.chmod(script_path, 0o644)

    begin
      result = getpwnam("alice")
      assert_equal NSS_STATUS_UNAVAIL, result.status
      assert_empty invocations
    ensure
      File.chmod(script_path, 0o755)
    end
  end

  it "drains helper output for set/end calls that pass no output buffer" do
    reset_script
    respond("setpwent", "x" * 10_000)

    assert_equal NSS_STATUS_SUCCESS, _nss_exec_setpwent(0)
    assert_equal [{"setpwent", ""}], invocations
  end

  it "treats output containing only line endings as empty" do
    reset_script
    respond("getpwnam", "\r\n", arg: "empty")

    result = getpwnam("empty")

    assert_equal NSS_STATUS_NOTFOUND, result.status
  end

  it "maps nonzero helper exit codes to NSS statuses" do
    reset_script
    respond("getpwnam", "", status: 1, arg: "one")
    respond("getpwnam", "", status: 2, arg: "two")
    respond("getpwnam", "", status: 3, arg: "three")
    respond("getpwnam", "", status: 42, arg: "fortytwo")

    assert_equal NSS_STATUS_NOTFOUND, getpwnam("one").status
    assert_equal NSS_STATUS_TRYAGAIN, getpwnam("two").status
    assert_equal NSS_STATUS_UNAVAIL, getpwnam("three").status
    assert_equal NSS_STATUS_UNAVAIL, getpwnam("fortytwo").status
  end
end
