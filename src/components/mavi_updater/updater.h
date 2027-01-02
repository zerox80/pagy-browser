// Copyright 2026 The mavi-browser Authors
// Use of this source code is governed by the MIT license in the LICENSE file.

#ifndef COMPONENTS_MAVI_UPDATER_UPDATER_H_
#define COMPONENTS_MAVI_UPDATER_UPDATER_H_

namespace mavi_updater {

// Starts the Windows update check once per process, in the background.
void MaybeStartUpdateCheck();

}  // namespace mavi_updater

#endif  // COMPONENTS_MAVI_UPDATER_UPDATER_H_
