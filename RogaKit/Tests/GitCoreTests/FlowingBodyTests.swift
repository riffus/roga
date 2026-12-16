import GitCore
import Testing

struct FlowingBodyTests {
    private func flowing(_ body: String) -> String {
        let id = ObjectID(hex: "da9ff97390adfc8a4a4b4c0f0a1481c9084145d5")!
        let ana = Signature(name: "Ana Kovac", email: "ana@example.com", time: 1_767_261_600, timeZoneOffset: 0)
        return CommitInfo(id: id, tree: id, parents: [], author: ana, committer: ana, message: "Subject\n\n" + body).flowingBody
    }

    @Test func joinsTheLinesOfEachParagraph() {
        #expect(flowing("""
            The forecast read every station each time it was opened, which took
            four seconds on a slow connection. It now keeps the last reading of
            each one.

            A station that hasn't answered for an hour still shows its last
            reading, with how old it is.
            """) == """
            The forecast read every station each time it was opened, which took four seconds on a slow connection. It now keeps the last reading of each one.

            A station that hasn't answered for an hour still shows its last reading, with how old it is.
            """)
    }

    /// People break lines at other widths too, and not always at the last word
    /// that fits.
    @Test func joinsLinesBrokenAtOtherWidths() {
        #expect(flowing("""
            Going back is often about redoing the last few commits rather than throwing them away, and the dialog
            only offered to lose them.
            """) == "Going back is often about redoing the last few commits rather than throwing them away, and the dialog only offered to lose them.")
        #expect(flowing("The options panel sits on a muted fill, and keeps its\nfixed slots.") == "The options panel sits on a muted fill, and keeps its fixed slots.")
    }

    @Test(arguments: [
        // Each was meant to be a line.
        "Closes #37\nCloses #38",
        "Adds a route prefix.\nAdds a reverse proxy.",
        // A list, with items long enough to have been broken.
        """
        - The list of stations has a filter, which keeps what was typed until
          the list closes.
        - A station with no readings says so in place of a chart that is empty
        1. The first step, which is as long as a line gets before it is broken
        2. The second
        """,
        // Code, a quote and a table.
        "Run this, which is as long as a line gets before anybody breaks one up:\n    swift test --filter ForecastTests",
        "```\nlet stations = try await forecast.stations(near: harbor, within: 20)\nprint(stations)\n```",
        "> The forecast was wrong for two days, and nobody was told that it was\n> wrong.",
        "| Station | What it reads, and how often it has been read since it opened |\n| --- | --- |",
        // Trailers, which can be longer than a line.
        "Signed-off-by: Ana Kovac of the harbor office <ana.kovac@harbor.example.com>\nReviewed-by: Theo Castellano <theo@example.com>",
        "It works now.\nCo-Authored-By: Ana Kovac of the harbor office <ana.kovac@example.com>\nFixes: 12",
        // No spaces to break at, or to join with.
        String(repeating: "潮", count: 40) + "\n" + String(repeating: "位", count: 40),
    ])
    func leavesLinesThatMeanSomethingApart(body: String) {
        #expect(flowing(body) == body)
    }

    @Test func leavesLinesTooLongToHaveBeenBroken() {
        let line = String(repeating: "word ", count: 30) + "end."
        #expect(flowing("\(line)\n\(line)") == "\(line)\n\(line)")
    }

    @Test func hasNothingForAMessageOfOneLine() {
        #expect(flowing("") == "")
    }
}
