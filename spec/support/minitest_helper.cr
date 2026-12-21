require "minitest/autorun"
require "file_utils"
require "../../src/libnss_exec"

module LibNssExecSpec
  ROOT        = File.join(Dir.tempdir, "libnss_exec_spec_#{Process.pid}")
  SCRIPT      = File.join(ROOT, "nss_exec")
  RESPONSES   = File.join(ROOT, "responses")
  INVOCATIONS = File.join(ROOT, "invocations.log")
  BUFFER_SIZE = 4096

  @@setup = false

  def self.setup
    return if @@setup
    @@setup = true
    FileUtils.mkdir_p(RESPONSES)

    script = [
      "#!/bin/bash",
      "DIR=\"$(cd \"$(dirname \"$0\")\" && pwd)\"",
      "CMD=\"${1:-}\"",
      "ARG=\"${2:-}\"",
      "printf '%s|%s\\n' \"$CMD\" \"$ARG\" >> \"$DIR/invocations.log\"",
      "KEY=\"$CMD\"",
      "if [ -n \"$ARG\" ]; then KEY=\"${CMD}_${ARG}\"; fi",
      "for candidate in \"$DIR/responses/$KEY\" \"$DIR/responses/$CMD\"; do",
      "  if [ -f \"$candidate\" ]; then",
      "    status=$(head -n 1 \"$candidate\")",
      "    tail -n +2 \"$candidate\"",
      "    exit \"$status\"",
      "  fi",
      "done",
      "exit 1",
    ].join("\n") + "\n"
    File.write(SCRIPT, script)
    File.chmod(SCRIPT, 0o755)
    ENV["NSS_EXEC_SCRIPT"] = SCRIPT
    at_exit { FileUtils.rm_rf(ROOT) }
  end

  def self.reset
    setup
    FileUtils.rm_rf(RESPONSES)
    FileUtils.mkdir_p(RESPONSES)
    File.delete(INVOCATIONS) if File.exists?(INVOCATIONS)
  end

  def self.respond(command : String, body : String = "", status : Int32 = 0, arg : String? = nil)
    setup
    key = arg.nil? ? command : "#{command}_#{arg}"
    File.write(File.join(RESPONSES, key), "#{status}\n#{body}")
  end

  def self.invocations : Array({String, String})
    return [] of {String, String} unless File.exists?(INVOCATIONS)
    File.read_lines(INVOCATIONS).map do |line|
      parts = line.split('|', 2)
      {parts[0], parts[1]? || ""}
    end
  end

  def self.cstr(ptr : UInt8*) : String
    String.new(Slice.new(ptr, LibC.strlen(ptr)))
  end

  def self.in_buffer?(ptr : UInt8*, buffer : UInt8*, buflen : Int32) : Bool
    return false if ptr.null?
    start = buffer.address
    ptr.address >= start && ptr.address < start + buflen.to_u64
  end

  def self.passwd_result(status : Int32, errno : Int32, result : LibC::Passwd,
                         buffer : UInt8*, buflen : Int32) : PasswdResult
    if status == NSS_STATUS_SUCCESS
      pointers = [result.pw_name, result.pw_passwd, result.pw_gecos, result.pw_dir, result.pw_shell]
      in_buffer = pointers.all? { |ptr| in_buffer?(ptr, buffer, buflen) }
      PasswdResult.new(
        status,
        errno,
        cstr(result.pw_name),
        cstr(result.pw_passwd),
        result.pw_uid.to_u32,
        result.pw_gid.to_u32,
        cstr(result.pw_gecos),
        cstr(result.pw_dir),
        cstr(result.pw_shell),
        in_buffer
      )
    else
      PasswdResult.new(status, errno, nil, nil, nil, nil, nil, nil, nil, false)
    end
  end

  def self.call_getpwnam(name : String, buflen : Int32 = BUFFER_SIZE) : PasswdResult
    setup
    result = uninitialized LibC::Passwd
    buffer = uninitialized UInt8[BUFFER_SIZE]
    errno = 0
    status = _nss_exec_getpwnam_r(name.to_unsafe, pointerof(result), buffer.to_unsafe, buflen.to_u64, pointerof(errno))
    passwd_result(status, errno, result, buffer.to_unsafe, buflen)
  end

  def self.call_getpwuid(uid : LibC::UidT, buflen : Int32 = BUFFER_SIZE) : PasswdResult
    setup
    result = uninitialized LibC::Passwd
    buffer = uninitialized UInt8[BUFFER_SIZE]
    errno = 0
    status = _nss_exec_getpwuid_r(uid, pointerof(result), buffer.to_unsafe, buflen.to_u64, pointerof(errno))
    passwd_result(status, errno, result, buffer.to_unsafe, buflen)
  end

  def self.call_getpwent(buflen : Int32 = BUFFER_SIZE) : PasswdResult
    setup
    result = uninitialized LibC::Passwd
    buffer = uninitialized UInt8[BUFFER_SIZE]
    errno = 0
    status = _nss_exec_getpwent_r(pointerof(result), buffer.to_unsafe, buflen.to_u64, pointerof(errno))
    passwd_result(status, errno, result, buffer.to_unsafe, buflen)
  end

  def self.group_result(status : Int32, errno : Int32, result : LibC::Group,
                        buffer : UInt8*, buflen : Int32) : GroupResult
    if status == NSS_STATUS_SUCCESS
      in_buffer = in_buffer?(result.gr_name, buffer, buflen) && in_buffer?(result.gr_passwd, buffer, buflen)
      members = [] of String
      if !result.gr_mem.null?
        in_buffer &&= in_buffer?(result.gr_mem.as(UInt8*), buffer, buflen)
        index = 0
        loop do
          ptr = result.gr_mem[index]
          break if ptr.null?
          in_buffer &&= in_buffer?(ptr, buffer, buflen)
          members << cstr(ptr)
          index += 1
        end
      end
      GroupResult.new(
        status,
        errno,
        cstr(result.gr_name),
        cstr(result.gr_passwd),
        result.gr_gid.to_u32,
        members,
        in_buffer
      )
    else
      GroupResult.new(status, errno, nil, nil, nil, [] of String, false)
    end
  end

  def self.call_getgrnam(name : String, buflen : Int32 = BUFFER_SIZE) : GroupResult
    setup
    result = uninitialized LibC::Group
    buffer = uninitialized UInt8[BUFFER_SIZE]
    errno = 0
    status = _nss_exec_getgrnam_r(name.to_unsafe, pointerof(result), buffer.to_unsafe, buflen.to_u64, pointerof(errno))
    group_result(status, errno, result, buffer.to_unsafe, buflen)
  end

  def self.call_getgrgid(gid : LibC::GidT, buflen : Int32 = BUFFER_SIZE) : GroupResult
    setup
    result = uninitialized LibC::Group
    buffer = uninitialized UInt8[BUFFER_SIZE]
    errno = 0
    status = _nss_exec_getgrgid_r(gid, pointerof(result), buffer.to_unsafe, buflen.to_u64, pointerof(errno))
    group_result(status, errno, result, buffer.to_unsafe, buflen)
  end

  def self.call_getgrent(buflen : Int32 = BUFFER_SIZE) : GroupResult
    setup
    result = uninitialized LibC::Group
    buffer = uninitialized UInt8[BUFFER_SIZE]
    errno = 0
    status = _nss_exec_getgrent_r(pointerof(result), buffer.to_unsafe, buflen.to_u64, pointerof(errno))
    group_result(status, errno, result, buffer.to_unsafe, buflen)
  end

  def self.shadow_result(status : Int32, errno : Int32, result : LibC::Spwd,
                         buffer : UInt8*, buflen : Int32) : ShadowResult
    if status == NSS_STATUS_SUCCESS
      pointers = [result.sp_namp, result.sp_pwdp]
      in_buffer = pointers.all? { |ptr| in_buffer?(ptr, buffer, buflen) }
      ShadowResult.new(
        status,
        errno,
        cstr(result.sp_namp),
        cstr(result.sp_pwdp),
        result.sp_lstchg.to_i64,
        result.sp_min.to_i64,
        result.sp_max.to_i64,
        result.sp_warn.to_i64,
        result.sp_inact.to_i64,
        result.sp_expire.to_i64,
        result.sp_flag.to_u64,
        in_buffer
      )
    else
      ShadowResult.new(status, errno, nil, nil, nil, nil, nil, nil, nil, nil, nil, false)
    end
  end

  def self.call_getspnam(name : String, buflen : Int32 = BUFFER_SIZE) : ShadowResult
    setup
    result = uninitialized LibC::Spwd
    buffer = uninitialized UInt8[BUFFER_SIZE]
    errno = 0
    status = _nss_exec_getspnam_r(name.to_unsafe, pointerof(result), buffer.to_unsafe, buflen.to_u64, pointerof(errno))
    shadow_result(status, errno, result, buffer.to_unsafe, buflen)
  end

  def self.call_getspent(buflen : Int32 = BUFFER_SIZE) : ShadowResult
    setup
    result = uninitialized LibC::Spwd
    buffer = uninitialized UInt8[BUFFER_SIZE]
    errno = 0
    status = _nss_exec_getspent_r(pointerof(result), buffer.to_unsafe, buflen.to_u64, pointerof(errno))
    shadow_result(status, errno, result, buffer.to_unsafe, buflen)
  end

  def self.call_initgroups(user : String, primary : UInt32,
                           initial : Array(UInt32) = [] of UInt32,
                           limit : Int64 = 0_i64,
                           capacity : Int64? = nil) : InitgroupsResult
    setup
    size = capacity || initial.size.to_i64
    if size > 0
      ptr = LibC.malloc((size.to_u64 * sizeof(LibC::GidT)).to_u64).as(LibC::GidT*)
      initial.each_with_index do |gid, index|
        ptr[index] = LibC::GidT.new(gid) if index < size
      end
    else
      ptr = Pointer(LibC::GidT).null
    end

    start = initial.size.to_i64
    errno = 0
    status = _nss_exec_initgroups_dyn(
      user.to_unsafe,
      LibC::GidT.new(primary),
      pointerof(start),
      pointerof(size),
      pointerof(ptr),
      limit,
      pointerof(errno)
    )

    groups = [] of UInt32
    if status == NSS_STATUS_SUCCESS && !ptr.null?
      index = 0_i64
      while index < start
        groups << ptr[index].to_u32
        index += 1
      end
    end
    LibC.free(ptr.as(Void*)) unless ptr.null?
    InitgroupsResult.new(status, errno, start, size, groups)
  end

  struct PasswdResult
    getter status : Int32
    getter errno : Int32
    getter name : String?
    getter passwd : String?
    getter uid : UInt32?
    getter gid : UInt32?
    getter gecos : String?
    getter dir : String?
    getter shell : String?
    getter? pointers_in_buffer : Bool

    def initialize(@status, @errno, @name, @passwd, @uid, @gid, @gecos, @dir, @shell, @pointers_in_buffer)
    end
  end

  struct GroupResult
    getter status : Int32
    getter errno : Int32
    getter name : String?
    getter passwd : String?
    getter gid : UInt32?
    getter members : Array(String)
    getter? pointers_in_buffer : Bool

    def initialize(@status, @errno, @name, @passwd, @gid, @members, @pointers_in_buffer)
    end
  end

  struct ShadowResult
    getter status : Int32
    getter errno : Int32
    getter name : String?
    getter passwd : String?
    getter lstchg : Int64?
    getter min : Int64?
    getter max : Int64?
    getter warn : Int64?
    getter inact : Int64?
    getter expire : Int64?
    getter flag : UInt64?
    getter? pointers_in_buffer : Bool

    def initialize(@status, @errno, @name, @passwd, @lstchg, @min, @max, @warn, @inact,
                   @expire, @flag, @pointers_in_buffer)
    end
  end

  struct InitgroupsResult
    getter status : Int32
    getter errno : Int32
    getter start : Int64
    getter size : Int64
    getter groups : Array(UInt32)

    def initialize(@status, @errno, @start, @size, @groups)
    end
  end

  module Helpers
    def reset_script
      LibNssExecSpec.reset
    end

    def respond(command : String, body : String = "", status : Int32 = 0, arg : String? = nil)
      LibNssExecSpec.respond(command, body, status, arg)
    end

    def invocations
      LibNssExecSpec.invocations
    end

    def script_path
      LibNssExecSpec.setup
      LibNssExecSpec::SCRIPT
    end

    def getpwnam(name : String, buflen : Int32 = LibNssExecSpec::BUFFER_SIZE)
      LibNssExecSpec.call_getpwnam(name, buflen)
    end

    def getpwuid(uid : LibC::UidT, buflen : Int32 = LibNssExecSpec::BUFFER_SIZE)
      LibNssExecSpec.call_getpwuid(uid, buflen)
    end

    def getpwent(buflen : Int32 = LibNssExecSpec::BUFFER_SIZE)
      LibNssExecSpec.call_getpwent(buflen)
    end

    def getgrnam(name : String, buflen : Int32 = LibNssExecSpec::BUFFER_SIZE)
      LibNssExecSpec.call_getgrnam(name, buflen)
    end

    def getgrgid(gid : LibC::GidT, buflen : Int32 = LibNssExecSpec::BUFFER_SIZE)
      LibNssExecSpec.call_getgrgid(gid, buflen)
    end

    def getgrent(buflen : Int32 = LibNssExecSpec::BUFFER_SIZE)
      LibNssExecSpec.call_getgrent(buflen)
    end

    def getspnam(name : String, buflen : Int32 = LibNssExecSpec::BUFFER_SIZE)
      LibNssExecSpec.call_getspnam(name, buflen)
    end

    def getspent(buflen : Int32 = LibNssExecSpec::BUFFER_SIZE)
      LibNssExecSpec.call_getspent(buflen)
    end

    def initgroups(user : String, primary : UInt32,
                   initial : Array(UInt32) = [] of UInt32,
                   limit : Int64 = 0_i64,
                   capacity : Int64? = nil)
      LibNssExecSpec.call_initgroups(user, primary, initial, limit, capacity)
    end
  end
end

module Minitest
  class Test
    include LibNssExecSpec::Helpers
  end
end
