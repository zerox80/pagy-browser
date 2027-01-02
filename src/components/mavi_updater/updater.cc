// Copyright 2026 The mavi-browser Authors
// Use of this source code is governed by the MIT license in the LICENSE file.

#include "components/mavi_updater/updater.h"

#include <cstddef>
#include <memory>
#include <string>
#include <string_view>

#include "base/environment.h"
#include "base/files/file_path.h"
#include "base/files/file_util.h"
#include "base/path_service.h"
#include "base/strings/string_util.h"
#include "build/build_config.h"

#if BUILDFLAG(IS_LINUX)
#include "base/nix/xdg_util.h"
#endif

#if BUILDFLAG(IS_WIN)
#include "base/command_line.h"
#include "base/containers/span.h"
#include "base/files/file.h"
#include "base/process/launch.h"
#include "base/process/process.h"
#include "base/strings/string_number_conversions.h"
#include "base/time/time.h"
#include "components/version_info/version_info.h"
#endif

namespace mavi_updater {
namespace {

constexpr size_t kMaxPendingUpdateFileSize = 128;
constexpr size_t kMaxReleaseTagLength = 64;

// The folder shared with the Linux and Windows update scripts.
base::FilePath StateDir() {
#if BUILDFLAG(IS_WIN)
  base::FilePath local_app_data;
  if (!base::PathService::Get(base::DIR_LOCAL_APP_DATA, &local_app_data)) {
    return base::FilePath();
  }
  return local_app_data.AppendASCII("mavi-browser-pc");
#elif BUILDFLAG(IS_LINUX)
  std::unique_ptr<base::Environment> env = base::Environment::Create();
  if (!env) {
    return base::FilePath();
  }
  return base::nix::GetXDGDirectory(env.get(), base::nix::kXdgConfigHomeEnvVar,
                                    base::nix::kDotConfigDir)
      .AppendASCII("mavi-browser-pc");
#else
  return base::FilePath();
#endif
}

bool IsValidReleaseTag(std::string_view tag) {
  // Release tags are v<major>.<minor>.<build>.<patch>, with an optional
  // -<rebuild> suffix, for example v159.0.8154.112-2.
  if (tag.size() < 8 || tag.size() > kMaxReleaseTagLength || tag[0] != 'v') {
    return false;
  }

  size_t pos = 1;
  for (int component = 0; component < 4; ++component) {
    const size_t first_digit = pos;
    while (pos < tag.size() && base::IsAsciiDigit(tag[pos])) {
      ++pos;
    }
    if (pos == first_digit) {
      return false;
    }
    if (component < 3) {
      if (pos == tag.size() || tag[pos] != '.') {
        return false;
      }
      ++pos;
    }
  }

  if (pos == tag.size()) {
    return true;
  }
  if (tag[pos] != '-') {
    return false;
  }

  ++pos;
  const size_t first_build_digit = pos;
  while (pos < tag.size() && base::IsAsciiDigit(tag[pos])) {
    ++pos;
  }
  return pos == tag.size() && pos != first_build_digit;
}

#if BUILDFLAG(IS_WIN)
// With MAVI_UPDATE_DEBUG=1 in the environment the browser writes to update.log
// there, like the PowerShell script does.
void DebugLog(const base::FilePath& state_dir, std::string_view line) {
  if (state_dir.empty()) {
    return;
  }
  base::CreateDirectory(state_dir);
  const std::string text = base::NumberToString(base::Time::Now()
                                                    .ToDeltaSinceWindowsEpoch()
                                                    .InMilliseconds()) +
                           " updater: " + std::string(line) + "\r\n";
  // Appending has to make the file if there is none yet.
  base::File log(state_dir.AppendASCII("update.log"),
                 base::File::FLAG_OPEN_ALWAYS | base::File::FLAG_APPEND);
  if (log.IsValid()) {
    log.WriteAtCurrentPosAndCheck(base::as_byte_span(text));
  }
}
#endif

}  // namespace

std::string GetPendingUpdateTag() {
  const base::FilePath state_dir = StateDir();
  if (state_dir.empty()) {
    return std::string();
  }

  std::string contents;
  if (!base::ReadFileToStringWithMaxSize(
          state_dir.AppendASCII("update-available"), &contents,
          kMaxPendingUpdateFileSize)) {
    return std::string();
  }

  const std::string_view tag =
      base::TrimWhitespaceASCII(contents, base::TRIM_ALL);
  if (!IsValidReleaseTag(tag)) {
    return std::string();
  }
  return std::string(tag);
}

void MaybeStartUpdateCheck() {
#if BUILDFLAG(IS_WIN)
  static bool started = false;
  if (started) {
    return;
  }
  started = true;

  const base::FilePath state_dir = StateDir();
  std::unique_ptr<base::Environment> env = base::Environment::Create();
  const bool debug = env && env->HasVar("MAVI_UPDATE_DEBUG");
  if (env && env->HasVar("MAVI_NO_UPDATE")) {
    if (debug) {
      DebugLog(state_dir, "turned off by MAVI_NO_UPDATE");
    }
    return;
  }

  base::FilePath exe_dir;
  if (!base::PathService::Get(base::DIR_EXE, &exe_dir)) {
    if (debug) {
      DebugLog(state_dir, "could not find the folder of chrome.exe");
    }
    return;
  }
  // The installer puts the script and the key next to chrome.dll, in the
  // folder of this version.
  const base::FilePath script =
      exe_dir.AppendASCII(version_info::GetVersionNumber())
          .AppendASCII("mavi-browser-update.ps1");
  if (!base::PathExists(script)) {
    if (debug) {
      DebugLog(state_dir, "no script: " + script.AsUTF8Unsafe());
    }
    return;
  }

  base::CreateDirectory(state_dir);
  const base::FilePath stamp = state_dir.AppendASCII("update-check");
  base::File::Info info;
  if (base::GetFileInfo(stamp, &info) &&
      base::Time::Now() - info.last_modified < base::Days(1)) {
    if (debug) {
      DebugLog(state_dir, "checked less than a day ago");
    }
    return;
  }
  base::WriteFile(stamp, "check");

  base::CommandLine cmdline(base::FilePath(L"powershell.exe"));
  cmdline.AppendArg("-NoProfile");
  cmdline.AppendArg("-NonInteractive");
  cmdline.AppendArg("-ExecutionPolicy");
  cmdline.AppendArg("Bypass");
  cmdline.AppendArg("-WindowStyle");
  cmdline.AppendArg("Hidden");
  cmdline.AppendArg("-File");
  cmdline.AppendArgPath(script);

  base::LaunchOptions options;
  options.start_hidden = true;
  // The check has to install after the browser closed, so it may not be in
  // the job object of the browser, that ends every process in it on exit.
  options.force_breakaway_from_job_ = true;
  base::Process process = base::LaunchProcess(cmdline, options);
  if (!process.IsValid()) {
    if (debug) {
      DebugLog(state_dir, "could not start PowerShell");
    }
    return;
  }
  if (debug) {
    DebugLog(state_dir, "started the check");
  }
  process.Close();
#endif
}

}  // namespace mavi_updater
