import Foundation
import CoreSpotlight

enum SpotlightMaintenance {
    /// Command-line entry used only for building and checking the system index.
    /// It uses the same candidate list and domain as the running app.
    static func reindexAndExit() -> Never {
        let scan = IndexScanner().scan()
        let curation = Curation.shared
        let items = SpotlightIndexer.candidates(from: scan.allIDs, nodes: scan.nodes)
        let fingerprint = SpotlightIndexer.fingerprint(for: items, curation: curation)
        let summaries = Dictionary(uniqueKeysWithValues: items.map {
            ($0.id, ContentSummary.make(
                for: $0,
                nodes: scan.nodes,
                children: scan.children,
                curation: curation
            ))
        })
        let indexer = SpotlightIndexer()
        var finished = false
        var exitCode: Int32 = 1

        indexer.rebuild(
            items: items,
            curation: curation,
            fingerprint: fingerprint,
            summaries: summaries
        ) { result in
            switch result {
            case .success(let count):
                print("SPOTLIGHT_INDEXED \(count)")
                exitCode = 0
            case .failure(let error):
                fputs("SPOTLIGHT_ERROR \(error.localizedDescription)\n", stderr)
            }
            finished = true
        }

        let deadline = Date().addingTimeInterval(60)
        while !finished && Date() < deadline {
            RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        }
        if !finished {
            fputs("SPOTLIGHT_ERROR timed out\n", stderr)
        }
        exit(exitCode)
    }

    static func queryAndExit(term: String) -> Never {
        let escaped = term.replacingOccurrences(of: "'", with: "\\'")
        let query = CSSearchQuery(
            queryString: "kMDItemDisplayName == '*\(escaped)*'cd",
            attributes: nil
        )
        var total = 0
        query.foundItemsHandler = { items in
            total += items.count
            for item in items {
                let title = item.attributeSet.title ?? ""
                let description = item.attributeSet.contentDescription ?? ""
                print("SPOTLIGHT_FOUND \(item.uniqueIdentifier) | \(item.domainIdentifier) | \(title) | \(description)")
            }
        }
        query.completionHandler = { error in
            if let error {
                print("SPOTLIGHT_QUERY_ERROR \(error.localizedDescription)")
            }
            print("SPOTLIGHT_QUERY_TOTAL \(total)")
            exit(error == nil ? 0 : 1)
        }
        query.start()
        let deadline = Date().addingTimeInterval(15)
        while Date() < deadline {
            RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        }
        print("SPOTLIGHT_QUERY_TIMEOUT")
        exit(2)
    }
}
