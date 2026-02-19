//
//  SemanticSearch.swift
//  offline-capabilty-coreML
//
//  Created by Sai Durga, Gudivada on 02/02/26

import Foundation

final class SemanticSearch {

    static let shared = SemanticSearch()
    private var indexed = false

    // Tune these based on your PDFs
    private let minScoreThreshold: Float = 0.15
    private let maxAnswerChars: Int = 1200

    // Returns ONLY the best matching answer (Top-1), but:
    // Uses keyword filtering to avoid wrong PDF
    // Auto-stitches next page if procedure continues (e.g., steps 1–6 split across pages)
    //Returns correct source (pdf + page + chunk)
    func search(query: String) -> String {

        print("Search started")

        if !indexed {
            print("Indexing documents...")
            indexDocuments()
            indexed = true
            print("Indexing complete")
        }

        let queryLower = query.lowercased()

        print("Creating query embedding")
        let queryEmbedding = EmbeddingService.shared.embed(text: query)
        guard !queryEmbedding.isEmpty else {
            return "Query embedding failed (empty)."
        }

        var records = SQLiteVectorStore.shared.fetchAllWithMeta()
        print("Records count (before filter): \(records.count)")
        guard !records.isEmpty else { return "No records indexed." }

        // Hybrid keyword filter to avoid wrong PDF
        let mustHaveAny = keywordHints(for: queryLower)
        if !mustHaveAny.isEmpty {
            let filtered = records.filter { rec in
                let t = rec.text.lowercased()
                return mustHaveAny.contains(where: { t.contains($0) })
            }
            if !filtered.isEmpty {
                records = filtered
                print("Records count (after filter): \(records.count)")
            } else {
                print("Filter removed all records; using full set.")
            }
        }

        // Top-1 scoring
        var bestScore: Float = -1
        var best: VectorRecord?

        for rec in records {
            let score = cosineSimilarity(queryEmbedding, rec.embedding)
            if score > bestScore {
                bestScore = score
                best = rec
            }
        }

        print("Best score:", bestScore)

        guard let bestRec = best else {
            return "No relevant answer found"
        }

        // Optional threshold (tune if needed)
        if bestScore < minScoreThreshold {
            return "No relevant answer found"
        }

        // Build final answer text
        var finalText = bestRec.text

        // Auto-stitch next page if it looks like a continuation
        if shouldStitchNextPage(for: queryLower) || looksLikeProcedure(finalText) {
            if let next = SQLiteVectorStore.shared.fetchFirstChunk(pdfName: bestRec.pdfName, page: bestRec.page + 1) {
                if looksLikeContinuation(next.text) {
                    finalText += "\n" + next.text
                    print("Stitched next page:", bestRec.page + 1)
                }
            }
        }

        // If query is “available accessories”, return a clean list instead of dumping a full chunk
        if queryLower.contains("accessor") && (queryLower.contains("available") || queryLower.contains("list")) {
            finalText = formatAccessoriesAnswer()
        }

        let preview = String(finalText.prefix(maxAnswerChars)).trimmingCharacters(in: .whitespacesAndNewlines)

        return """
        Source: \(bestRec.pdfName) — Page: \(bestRec.page) 
        
        \(preview)
        """
    }

    // MARK: - Indexing

    private func indexDocuments() {
        // Clear old vectors to avoid duplicates across app runs
        SQLiteVectorStore.shared.clearAll()

        let chunks = PDFLoader.loadAllPDFChunks(chunkSize: 1200, overlap: 200)
        print("Chunks loaded:", chunks.count)

        for c in chunks {
            let cleaned = c.text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard cleaned.count > 60 else { continue }

            let embedding = EmbeddingService.shared.embed(text: cleaned)
            guard !embedding.isEmpty else { continue }

            SQLiteVectorStore.shared.insert(
                pdfName: c.pdfName,
                page: c.page,
                chunkIndex: c.chunkIndex,
                text: cleaned,
                embedding: embedding
            )
        }
    }

    // MARK: - Keyword Hints (Hybrid Filter)

    private func keywordHints(for queryLower: String) -> [String] {
        // Expand as you add more PDFs
        if queryLower.contains("pin") || queryLower.contains("passcode") {
            return ["passcode", "touch id", "change passcode"]
        }
        if queryLower.contains("wifi") || queryLower.contains("wi-fi") {
            return ["wi-fi", "jetnet", "enterprise", "join", "trust"]
        }
        if queryLower.contains("accessor") {
            return ["adapter", "cable", "keyboard", "pencil", "otterbox", "hdmi", "charger", "usb"]
        }
        return []
    }

    // MARK: - Procedure Stitching

    private func shouldStitchNextPage(for queryLower: String) -> Bool {
        // If the user asks a "how to" or steps-based question, stitching often helps
        return queryLower.contains("how to") || queryLower.contains("steps") || queryLower.contains("change")
    }

    private func looksLikeProcedure(_ text: String) -> Bool {
        // Common numbered list patterns
        return text.contains("1.") || text.contains("2.") || text.contains("3.")
    }

    private func looksLikeContinuation(_ nextPageText: String) -> Bool {
        // Continuation markers
        let t = nextPageText
        return t.contains("4.") || t.contains("5.") || t.contains("6.") || t.lowercased().contains("enter your")
    }

    // MARK: - Accessories Formatting

    private func formatAccessoriesAnswer() -> String {
        // Pull all chunks from accessories PDF and extract list-like lines
        let all = SQLiteVectorStore.shared.fetchAllWithMeta()
            .filter { $0.pdfName.lowercased().contains("accessor") }

        guard !all.isEmpty else { return "No accessories document found in index." }

        let bigText = all.map(\.text).joined(separator: "\n")
        let lines = bigText
            .split(separator: "\n")
            .map { String($0).trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }

        // Keep “item-like” lines (basic heuristics)
        let useful = lines.filter { line in
            let l = line.lowercased()
            if l.contains("adapter") || l.contains("cable") || l.contains("pencil") || l.contains("keyboard") || l.contains("otterbox") { return true }
            if line.contains("$") { return true }
            if line.range(of: #"(\d{2,}-\d{5,}|\b[A-Z0-9]{6,}\b)"#, options: .regularExpression) != nil { return true }
            return false
        }

        if useful.isEmpty {
            // fallback
            return String(bigText.prefix(maxAnswerChars))
        }

        // Return a clean list (limit to avoid huge response)
        return useful.prefix(60).joined(separator: "\n")
    }

    // MARK: - Cosine Similarity

    private func cosineSimilarity(_ a: [Float], _ b: [Float]) -> Float {
        guard a.count == b.count, !a.isEmpty else { return 0 }

        var dot: Float = 0
        var normA: Float = 0
        var normB: Float = 0

        for i in 0..<a.count {
            dot += a[i] * b[i]
            normA += a[i] * a[i]
            normB += b[i] * b[i]
        }

        let denom = sqrt(normA) * sqrt(normB)
        if denom == 0 { return 0 }

        let v = dot / denom
        return v.isNaN ? 0 : v
    }
}
