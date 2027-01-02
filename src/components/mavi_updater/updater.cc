// Copyright 2026 The mavi-browser Authors
// Use of this source code is governed by the MIT license in the LICENSE file.

#include "components/mavi_updater/updater.h"

#include "build/build_config.h"

#if BUILDFLAG(IS_WIN)
#include <memory>
#include <string>

#include "base/command_line.h"
#include "base/environment.h"
#include "base/files/file.h"
#include "base/files/file_path.h"
#include "base/files/file_util.h"
#include "base/path_service.h"
#include "base/process/launch.h"
#include "base/process/process.h"
#include "base/time/time.h"
#endif

namespace mavi_updater {

void MaybeStartUpdateCheck() {
#if BUILDFLAG(IS_WIN)
  static bool started = false;
  if (started) {
    return;
  }
  started = true;

  std::unique_ptr<base::Environment> env = base::Environment::Create();
  if (env && env->HasVar("MAVI_NO_UPDATE")) {
    return;
  }

  base::FilePath exe_dir;
  if (!base::PathService::Get(base::DIR_EXE, &exe_dir)) {
    return;
  }
  const base::FilePath script =
      exe_dir.AppendASCII("mavi-browser-update.ps1");
  if (!base::PathExists(script)) {
    return;
  }

  base::FilePath local_app_data;
  if (!base::PathService::Get(base::DIR_LOCAL_APP_DATA, &local_app_data)) {
    return;
  }
  const base::FilePath state_dir =
      local_app_data.AppendASCII("mavi-browser-pc");
  base::CreateDirectory(state_dir);
  const base::FilePath stamp = state_dir.AppendASCII("update-check");
  base::File::Info info;
  if (base::GetFileInfo(stamp, &info) &&
      base::Time::Now() - info.last_modified < base::Days(1)) {
    return;
  }
  base::WriteFile(stamp, "check");

  base::CommandLine cmdline((base::FilePath(L"powershell.exe")));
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
  base::LaunchProcess(cmdline, options);
#endif
}

}  // namespace mavi_updater
