// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

extension BinaryFloatingPoint {
    static func rounding(operations: Int, at magnitude: Self) -> Self {
        Self(operations) * abs(magnitude).ulp
    }

    static func floatRounding(operations: Int, at magnitude: Self) -> Self {
        Self(operations) * Self(abs(Float(magnitude)).ulp)
    }
}
