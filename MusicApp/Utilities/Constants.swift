//
//  Constants.swift
//  MusicApp
//
//  Created by Philippe Beland on 2026-04-04.
//

import Foundation

extension String {
    /// The string with leading/trailing whitespace and newlines removed.
    var trimmed: String {
        trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// The trimmed string, or `nil` if it is empty after trimming.
    /// Handy for optional text columns so blank fields become `NULL` rather than "".
    var trimmedOrNil: String? {
        let value = trimmed
        return value.isEmpty ? nil : value
    }
}
