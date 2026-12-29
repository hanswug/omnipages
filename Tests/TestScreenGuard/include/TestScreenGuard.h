// SPDX-License-Identifier: GPL-2.0-only
#pragma once

// Tests run on a Mac somebody is working on. Linked into the test bundle only, this keeps every
// window of the test process invisible and click-through, stops it from taking the front, and
// answers an alert with "cancel" without showing it.

// How many alerts were answered that way, and what the last one said.
int omni_test_guard_refused_alerts(void);
const char *omni_test_guard_last_alert(void);

// What the window server was really told, whatever the window says about itself. Takes an NSWindow.
double omni_test_guard_real_alpha(void *window);
int omni_test_guard_really_ignores_mouse(void *window);
