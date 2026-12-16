/// How a file's diff is laid out (decision 74).
public enum DiffLayout: String, Sendable, CaseIterable {
    /// Only the hunks: each change with a few lines around it, under a header
    /// that says where in the file it is.
    case hunks
    /// The whole file, with its changes where they are in it, and no headers.
    case inline
}

/// One side of a change, for showing the two beside each other (decision 189).
public enum DiffSide: Sendable {
    /// The file before the change.
    case old
    /// The file after it.
    case new
}
