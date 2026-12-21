import Foundation

// The tested files use the app's localization helpers; the tests run in English.
func L(_ key: String) -> String { key }
func LF(_ key: String, _ args: CVarArg...) -> String { String(format: key, arguments: args) }
