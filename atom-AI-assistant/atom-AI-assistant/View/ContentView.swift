//
//  ContentView.swift
//  atom-AI-assistant
//
//  Created by Nangunuri, Rachana on 2/11/26.
//

import SwiftUI
import QuickLook

struct Message: Identifiable {
    let id = UUID()
    let text: String
    let images: [UIImage]
    let documents: [URL]
}

// MARK: - Preview Item Wrappers
struct PreviewImage: Identifiable {
    let id = UUID()
    let image: UIImage
}

struct PreviewDocument: Identifiable {
    let id = UUID()
    let url: URL
}

struct ContentView: View {
    @State private var messages: [Message] = []
    @State private var previewImage: PreviewImage?
    @State private var previewDocument: PreviewDocument?
    @State private var isSearching: Bool = false
    
    var body: some View {
        VStack(spacing: 12) {
            Text("ATOM AI Assistant")
                .font(.title)
                .padding(.top, 8)

            MessageComposerView { message, images, documents in
                messages.append(Message(text: message, images: images, documents: documents))
                
                guard !isSearching else { return }

                    // Show only one Q&A at a time
                    messages.removeAll()

                
                // TODO: trigger your send action here
                isSearching = true
                Task {
                    let answer = SemanticSearch.shared.search(query: message)
                    await MainActor.run {
                        self.isSearching = false
                        self.messages.append(Message(text: answer, images: [], documents: []))
                    }
                }
                
            }

            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(messages) { message in
                        VStack(alignment: .leading, spacing: 8) {
                            if !message.text.isEmpty {
                                Text(message.text)
                                    .background(RoundedRectangle(cornerRadius: 12).fill(Color(.secondarySystemGroupedBackground)))
                                    .font(.title3)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }
                            
                            if !message.images.isEmpty {
                                ScrollView(.horizontal, showsIndicators: false) {
                                    HStack(spacing: 8) {
                                        ForEach(message.images.indices, id: \.self) { index in
                                            Image(uiImage: message.images[index])
                                                .resizable()
                                                .scaledToFill()
                                                .frame(width: 120, height: 120)
                                                .clipShape(RoundedRectangle(cornerRadius: 12))
                                                .onTapGesture {
                                                    previewImage = PreviewImage(image: message.images[index])
                                                }
                                        }
                                    }
                                }
                            }
                            
                            if !message.documents.isEmpty {
                                VStack(alignment: .leading, spacing: 4) {
                                    ForEach(message.documents.indices, id: \.self) { index in
                                        HStack {
                                            Image(systemName: "doc.fill")
                                                .foregroundStyle(.blue)
                                            Text(message.documents[index].lastPathComponent)
                                                .font(.caption)
                                                .lineLimit(1)
                                        }
                                        .padding(8)
                                        .background(RoundedRectangle(cornerRadius: 8).fill(Color(.tertiarySystemGroupedBackground)))
                                        .onTapGesture {
                                            previewDocument = PreviewDocument(url: message.documents[index])
                                        }
                                    }
                                }
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        
                        Divider()
                            .padding(.vertical, 8)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(.horizontal, 12)
        .sheet(item: $previewImage) { item in
            ImageViewerSheet(image: item.image)
        }
        .sheet(item: $previewDocument) { item in
            DocumentViewerSheet(documentURL: item.url)
        }
    }
}

#Preview {
    ContentView()
}
