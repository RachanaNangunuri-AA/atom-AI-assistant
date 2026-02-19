//
//  EmbeddingService.swift
//  offline-capabilty-coreML
//
//  Created by Sai Durga, Gudivada on 02/02/26.

import Foundation
import CoreML

final class EmbeddingService {

    static let shared = EmbeddingService()

    private let model: MiniLMEmbedding
    private let tokenizer = WordPieceTokenizer()

    private let maxLen = 128

    // MiniLM standard tokens
    private let clsId: Int32 = 101
    private let sepId: Int32 = 102
    private let padId: Int32 = 0

    private init() {
        model = try! MiniLMEmbedding(configuration: MLModelConfiguration())
    }

    func embed(text: String) -> [Float] {

        let cleaned = text.trimmingCharacters(in: .whitespacesAndNewlines)

        guard !cleaned.isEmpty else { return [] }

        // Tokenize
        var tokens = tokenizer.tokenize(cleaned)

        // Add CLS + SEP
        tokens.insert(clsId, at: 0)
        tokens.append(sepId)

        // Truncate
        if tokens.count > maxLen {
            tokens = Array(tokens.prefix(maxLen))
            tokens[maxLen - 1] = sepId
        }

        // Attention mask BEFORE padding
        var mask: [Int32] = Array(repeating: 1, count: tokens.count)

        // Pad
        if tokens.count < maxLen {
            let padCount = maxLen - tokens.count
            tokens += Array(repeating: padId, count: padCount)
            mask += Array(repeating: 0, count: padCount)
        }

        guard let inputIDs = makeMLMultiArray(tokens),
              let attentionMask = makeMLMultiArray(mask) else {
            return []
        }

        let input = MiniLMEmbeddingInput(
            input_ids: inputIDs,
            attention_mask: attentionMask
        )

        guard let output = try? model.prediction(input: input) else {
            return []
        }

        let vec = mlMultiArrayToFloatArray(output.embedding)

        return l2Normalize(vec)
    }

    private func makeMLMultiArray(_ values: [Int32]) -> MLMultiArray? {

        guard let arr = try? MLMultiArray(
            shape: [1, NSNumber(value: values.count)],
            dataType: .int32
        ) else {
            return nil
        }

        for (i, v) in values.enumerated() {
            arr[[0, NSNumber(value: i)]] = NSNumber(value: v)
        }

        return arr
    }

    private func mlMultiArrayToFloatArray(_ mlArray: MLMultiArray) -> [Float] {

        let ptr = UnsafeMutablePointer<Float>(OpaquePointer(mlArray.dataPointer))

        let buffer = UnsafeBufferPointer(
            start: ptr,
            count: mlArray.count
        )

        return Array(buffer)
    }

    private func l2Normalize(_ v: [Float]) -> [Float] {

        var sum: Float = 0

        for x in v {
            sum += x * x
        }

        let norm = sqrt(sum)

        guard norm > 0 else { return v }

        return v.map { $0 / norm }
    }
}
