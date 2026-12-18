// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2023- Mapiah Ltda

/// Limits compatible with JavaScript (used in a browser): the largest
/// integers a JavaScript number represents exactly, -(2^53 - 1) and 2^53 - 1.
/// A browser does not compile the 64-bit literals of the Dart VM limits.
const int mpMinimumInt = -9007199254740991;
const int mpMaximumInt = 9007199254740991;
