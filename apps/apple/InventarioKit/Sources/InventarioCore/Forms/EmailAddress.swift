extension String {
    /// Whether this can be an email address: an "@" that is neither at its start nor at its end, and no space. Only the
    /// server that sends the email knows more.
    public var isEmailAddress: Bool {
        let address = trimmed
        return address.dropFirst().dropLast().contains("@") && !address.contains(" ")
    }
}
