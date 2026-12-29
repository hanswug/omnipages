// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import Foundation
import OmniWMAutomation

extension IPCJSONWriter {
    mutating func value(_ value: borrowing IPCWorkspaceRequest) throws {
        switch value {
        case let .focusName(target):
            begin(123)
            var first = true
            self.key("name", &first)
            try self.value("focus-name")
            self.key("workspaceTarget", &first)
            try self.value(target)
            end(125)
        case let .moveToMonitor(target, direction, force):
            begin(123)
            var first = true
            self.key("direction", &first)
            try self.value(direction)
            self.key("force", &first)
            try self.value(force)
            self.key("name", &first)
            try self.value("move-to-monitor")
            self.key("workspaceTarget", &first)
            try self.value(target)
            end(125)
        case let .rename(target, displayName):
            begin(123)
            var first = true
            self.key("displayName", &first)
            try self.value(displayName)
            self.key("name", &first)
            try self.value("rename")
            self.key("workspaceTarget", &first)
            try self.value(target)
            end(125)
        }
    }

    mutating func value(_ value: borrowing IPCCycleDirection) throws {
        try self.value(value.rawValue)
    }

    mutating func value(_ value: borrowing IPCWindowRequest) throws {
        begin(123)
        var first = true
        if let fieldValue = value.change {
            self.key("change", &first)
            try self.value(fieldValue)
        }
        if let fieldValue = value.columnIndex {
            self.key("columnIndex", &first)
            try self.value(fieldValue)
        }
        if let fieldValue = value.cycle {
            self.key("cycle", &first)
            try self.value(fieldValue)
        }
        if let fieldValue = value.direction {
            self.key("direction", &first)
            try self.value(fieldValue)
        }
        self.key("name", &first)
        try self.value(value.name)
        if let fieldValue = value.scratchpadIndex {
            self.key("scratchpadIndex", &first)
            try self.value(fieldValue)
        }
        self.key("windowId", &first)
        try self.value(value.windowId)
        if let fieldValue = value.workspaceTarget {
            self.key("workspaceTarget", &first)
            try self.value(fieldValue)
        }
        end(125)
    }

    mutating func value(_ value: borrowing IPCWindowGatherReach) throws {
        try self.value(value.rawValue)
    }

    mutating func value(_ value: borrowing IPCWindowGatherRequest) throws {
        begin(123)
        var first = true
        self.key("from", &first)
        try self.value(value.from)
        self.key("windowIds", &first)
        try self.value(value.windowIds)
        end(125)
    }

    mutating func value(_ value: borrowing IPCDwindleRequest) throws {
        begin(123)
        var first = true
        self.key("name", &first)
        try self.value(value.name)
        self.key("tree", &first)
        try self.value(value.tree)
        end(125)
    }

    mutating func value(_ value: borrowing IPCSubscribeRequest) throws {
        begin(123)
        var first = true
        self.key("allChannels", &first)
        try self.value(value.allChannels)
        self.key("channels", &first)
        try self.value(value.channels)
        self.key("sendInitial", &first)
        try self.value(value.sendInitial)
        end(125)
    }

    mutating func value(_ value: borrowing IPCRequest.Payload) throws {
        switch value {
        case let .none(payload):
            try self.value(payload)
        case let .command(payload):
            try self.value(payload)
        case let .capture(payload):
            try self.value(payload)
        case let .query(payload):
            try self.value(payload)
        case let .rule(payload):
            try self.value(payload)
        case let .workspace(payload):
            try self.value(payload)
        case let .window(payload):
            try self.value(payload)
        case let .windowGather(payload):
            try self.value(payload)
        case let .dwindle(payload):
            try self.value(payload)
        case let .subscribe(payload):
            try self.value(payload)
        }
    }

    mutating func value(_ value: borrowing IPCRequest) throws {
        begin(123)
        var first = true
        if let fieldValue = value.authorizationToken {
            self.key("authorizationToken", &first)
            try self.value(fieldValue)
        }
        self.key("id", &first)
        try self.value(value.id)
        self.key("kind", &first)
        try self.value(value.kind)
        self.key("payload", &first)
        try self.value(value.payload)
        self.key("version", &first)
        try self.value(value.version)
        end(125)
    }
}
