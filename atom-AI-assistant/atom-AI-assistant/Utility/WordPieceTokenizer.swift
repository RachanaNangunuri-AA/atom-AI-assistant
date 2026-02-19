//
//  WordPieceTokenizer.swift
//  offline-capabilty-coreML
//
//  Created by Sai Durga, Gudivada on 12/02/26.


import Foundation

final class WordPieceTokenizer {

    private let vocab: [String: Int]

    private let unkToken = "[UNK]"

    init() {

        guard let url = Bundle.main.url(forResource: "vocab", withExtension: "txt"),
              let text = try? String(contentsOf: url) else {

            fatalError("vocab.txt not found in bundle")
        }

        var map: [String: Int] = [:]

        let tokens = text.components(separatedBy: .newlines)

        for (i, token) in tokens.enumerated() {
            map[token] = i
        }

        vocab = map
    }

    func tokenize(_ text: String) -> [Int32] {

        let words = text
            .lowercased()
            .replacingOccurrences(of: "\n", with: " ")
            .split(separator: " ")
            .map(String.init)

        var output: [Int32] = []

        for word in words {

            if let id = vocab[word] {
                output.append(Int32(id))
                continue
            }

            let chars = Array(word)
            var start = 0
            var subTokens: [Int32] = []

            while start < chars.count {

                var end = chars.count
                var found: Int32?

                while start < end {

                    var piece = String(chars[start..<end])

                    if start > 0 {
                        piece = "##" + piece
                    }

                    if let id = vocab[piece] {
                        found = Int32(id)
                        break
                    }

                    end -= 1
                }

                if let id = found {
                    subTokens.append(id)
                    start = end
                } else {
                    subTokens = [Int32(vocab[unkToken] ?? 100)]
                    break
                }
            }

            output.append(contentsOf: subTokens)
        }

        return output
    }
}
