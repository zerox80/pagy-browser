// Copyright 2026 The mavi-browser Authors
// Use of this source code is governed by the MIT license in the LICENSE file.

#ifndef COMPONENTS_MAVI_UPDATER_UPDATER_H_
#define COMPONENTS_MAVI_UPDATER_UPDATER_H_

#include <string>

namespace mavi_updater {

// Returns the validated release tag from the pending-update marker, or an
// empty string if no readable, valid marker exists.
std::string GetPendingUpdateTag();

// Starts the Windows update check once per process, in the background.
void MaybeStartUpdateCheck();

}  // namespace mavi_updater

#endif  // COMPONENTS_MAVI_UPDATER_UPDATER_H_
