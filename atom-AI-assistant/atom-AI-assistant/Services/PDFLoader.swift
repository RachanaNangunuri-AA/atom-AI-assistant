//
//  PDFLoader.swift
//  offline-capabilty-coreML
//
//  Created by Sai Durga, Gudivada on 02/02/26.

import PDFKit
import UIKit
import Foundation

struct PDFChunk: Codable {
    let pdfName: String
    let page: Int
    let chunkIndex: Int
    let text: String
}

final class PDFLoader {
    // Loads embedded text from PDFs and returns chunked results WITH metadata.
    static func loadAllPDFChunks(
        chunkSize: Int = 1200,
        overlap: Int = 200
    ) -> [PDFChunk] {

        guard let pdfURLs = Bundle.main.urls(forResourcesWithExtension: "pdf", subdirectory: nil) else {
            return []
        }

        var out: [PDFChunk] = []

        for url in pdfURLs {
            guard let doc = PDFDocument(url: url) else { continue }
            let pdfName = url.deletingPathExtension().lastPathComponent

            for pageIndex0 in 0..<doc.pageCount {
                guard let page = doc.page(at: pageIndex0) else { continue }

                // Embedded text only 
                guard let raw = page.string else { continue }
                let normalized = normalize(raw)
                guard !normalized.isEmpty else { continue }

                let chunkTexts = chunkText(normalized, chunkSize: chunkSize, overlap: overlap)
                for (i, t) in chunkTexts.enumerated() {
                    out.append(PDFChunk(
                        pdfName: pdfName,
                        page: pageIndex0 + 1,      // convert to 1-based
                        chunkIndex: i,
                        text: t
                    ))
                }
            }
        }

        return out
    }

    // MARK: - Helpers

    private static func normalize(_ text: String) -> String {
        let cleaned = text
            .replacingOccurrences(of: "\r", with: "\n")
            .replacingOccurrences(of: "\t", with: " ")

        let lines = cleaned
            .split(separator: "\n", omittingEmptySubsequences: false)
            .map { $0.trimmingCharacters(in: .whitespaces) }

        let rejoined = lines.joined(separator: "\n")
        let compact = rejoined.replacingOccurrences(of: "\n\n\n+", with: "\n\n", options: .regularExpression)

        return compact.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Simple character-based chunking with overlap (works well for embeddings).
    private static func chunkText(_ text: String, chunkSize: Int, overlap: Int) -> [String] {
        guard chunkSize > 0 else { return [] }
        let safeOverlap = max(0, min(overlap, chunkSize - 1))

        let chars = Array(text)
        var start = 0
        var chunks: [String] = []

        while start < chars.count {
            let end = min(start + chunkSize, chars.count)
            let chunk = String(chars[start..<end]).trimmingCharacters(in: .whitespacesAndNewlines)
            if !chunk.isEmpty { chunks.append(chunk) }

            if end == chars.count { break }
            start = end - safeOverlap
        }

        return chunks
    }
}

