import SwiftUI
internal import Speech
import PhotosUI
import UniformTypeIdentifiers
import QuickLook

struct MessageComposerView: View {
    @StateObject private var vm = MessageComposerViewModel()
    @State private var showingImagePicker = false
    @State private var showingDocumentPicker = false
    @State private var selectedImages: [UIImage] = []
    @State private var selectedDocuments: [URL] = []
    @State private var showingAttachmentOptions = false
    @State private var previewImage: PreviewImage?
    @State private var previewDocument: PreviewDocument?

    var onSend: (String, [UIImage], [URL]) -> Void

    var body: some View {
        ZStack(alignment: .topLeading) {
            // Background rounded container
            RoundedRectangle(cornerRadius: 28, style: .continuous)
                .stroke(Color.primary.opacity(0.3), lineWidth: 1.5)
                .background(
                    RoundedRectangle(cornerRadius: 28, style: .continuous)
                        .fill(Color(.systemBackground))
                )

            VStack(alignment: .leading, spacing: 2) {
                // Attachments preview
                if !selectedImages.isEmpty || !selectedDocuments.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(selectedImages.indices, id: \.self) { index in
                                ZStack(alignment: .topTrailing) {
                                    Image(uiImage: selectedImages[index])
                                        .resizable()
                                        .scaledToFill()
                                        .frame(width: 80, height: 80)
                                        .clipShape(RoundedRectangle(cornerRadius: 8))
                                        .onTapGesture {
                                            previewImage = PreviewImage(image: selectedImages[index])
                                        }
                                    
                                    Button {
                                        selectedImages.remove(at: index)
                                    } label: {
                                        Image(systemName: "xmark.circle.fill")
                                            .font(.system(size: 18))
                                            .foregroundStyle(.white, .red)
                                    }
                                    .offset(x: 5, y: -5)
                                }
                            }
                            
                            ForEach(selectedDocuments.indices, id: \.self) { index in
                                ZStack(alignment: .topTrailing) {
                                    VStack(spacing: 4) {
                                        Image(systemName: "doc.fill")
                                            .font(.system(size: 28))
                                            .foregroundStyle(.blue)
                                        Text(selectedDocuments[index].lastPathComponent)
                                            .font(.caption2)
                                            .lineLimit(2)
                                    }
                                    .frame(width: 80, height: 80)
                                    .background(Color(.secondarySystemGroupedBackground))
                                    .clipShape(RoundedRectangle(cornerRadius: 8))
                                    .onTapGesture {
                                        previewDocument = PreviewDocument(url: selectedDocuments[index])
                                    }
                                    
                                    Button {
                                        selectedDocuments.remove(at: index)
                                    } label: {
                                        Image(systemName: "xmark.circle.fill")
                                            .font(.system(size: 18))
                                            .foregroundStyle(.white, .red)
                                    }
                                    .offset(x: 5, y: -5)
                                }
                            }
                        }
                        .padding(.horizontal, 12)
                        .padding(.top, 4)
                    }
                }
                
                // TextEditor with placeholder
                ZStack(alignment: .topLeading) {
                    if vm.text.isEmpty {
                        Text("Type a message or use the mic…")
                            .foregroundStyle(Color.secondary)
                            .padding(.top, 6)
                            .font(.title3)
                            .padding(.horizontal, 20)
                            .accessibilityHidden(true)
                    }
                    TextEditor(text: $vm.text)
                        .font(.system(.body, design: .rounded))
                        .scrollContentBackground(.hidden)
                        .padding(.horizontal, 12)
                        .padding(.top, 2)
                        .frame(height: 120)
                        .accessibilityLabel("Message input")
                }

                // Bottom bar: right-aligned controls
                HStack {
                    // Attachment button
                    Button {
                        showingAttachmentOptions = true
                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    } label: {
                        Image(systemName: "paperclip.circle")
                            .font(.system(size: 22, weight: .regular))
                    }
                    .accessibilityLabel("Add attachment")
                    
                    Spacer()
                    // Read-aloud button
                    Button {
                        vm.toggleSpeak()
                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    } label: {
                        Image(systemName: vm.isSpeaking ? "speaker.wave.2.circle.fill" : "speaker.wave.2.circle")
                            .font(.system(size: 22, weight: .regular))
                    }
                    .accessibilityLabel(vm.isSpeaking ? "Stop reading" : "Read text aloud")
                    .disabled(vm.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    .opacity(vm.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? 0.4 : 1.0)

                    // Mic / Stop
                    Button {
                        vm.toggleDictation()
                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    } label: {
                        Image(systemName: vm.isRecording ? "stop.circle.fill" : "mic.circle")
                            .font(.system(size: 26, weight: .regular))
                    }
                    .padding(.leading, 6)
                    .accessibilityLabel(vm.isRecording ? "Stop dictation" : "Start dictation")
                    .disabled(!(vm.micAuthorized && vm.speechAuthorized == .authorized))
                    .opacity((vm.micAuthorized && vm.speechAuthorized == .authorized) ? 1.0 : 0.4)
                    
                    // Send arrow (inline)
                    if !vm.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || !selectedImages.isEmpty || !selectedDocuments.isEmpty {
                        Button {
                            let message = vm.text.trimmingCharacters(in: .whitespacesAndNewlines)
                            let images = selectedImages
                            let documents = selectedDocuments
                            vm.clearText()
                            selectedImages.removeAll()
                            selectedDocuments.removeAll()
                            onSend(message, images, documents)
                            UIImpactFeedbackGenerator(style: .rigid).impactOccurred()
                        } label: {
                            Image(systemName: "arrow.up.circle.fill")
                                .font(.system(size: 28, weight: .semibold))
                                .foregroundStyle(Color.accentColor)
                        }
                        .padding(.leading, 6)
                        .accessibilityLabel("Send")
                    }
                }
                .padding(.horizontal, 12)
                .padding(.bottom, 2)
            }
            .padding(.top, 6)
            .padding(.bottom, 6)
            .padding(.trailing, 6)
        }
        .padding(.horizontal, 16)
        .fixedSize(horizontal: false, vertical: true)
        .onAppear { vm.requestPermissions() }
        .animation(.spring(response: 0.25, dampingFraction: 0.9), value: vm.text)
        .animation(.spring(response: 0.25, dampingFraction: 0.9), value: selectedImages.count)
        .animation(.spring(response: 0.25, dampingFraction: 0.9), value: selectedDocuments.count)
        .animation(.easeInOut(duration: 0.2), value: vm.isRecording)
        .accessibilityElement(children: .contain)
        .confirmationDialog("Add Attachment", isPresented: $showingAttachmentOptions) {
            Button("Photo Library") {
                showingImagePicker = true
            }
            Button("Document") {
                showingDocumentPicker = true
            }
            Button("Cancel", role: .cancel) { }
        }
        .sheet(isPresented: $showingImagePicker) {
            ImagePicker(selectedImages: $selectedImages)
        }
        .sheet(isPresented: $showingDocumentPicker) {
            DocumentPicker(selectedDocuments: $selectedDocuments)
        }
        .sheet(item: $previewImage) { item in
            ImageViewerSheet(image: item.image)
        }
        .sheet(item: $previewDocument) { item in
            DocumentViewerSheet(documentURL: item.url)
        }
    }
}

// MARK: - Image Viewer Sheet
struct ImageViewerSheet: View {
    let image: UIImage
    @Environment(\.dismiss) private var dismiss
    @State private var scale: CGFloat = 1.0
    @State private var lastScale: CGFloat = 1.0
    
    var body: some View {
        NavigationView {
            GeometryReader { geometry in
                ScrollView([.horizontal, .vertical], showsIndicators: false) {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFit()
                        .frame(width: geometry.size.width * scale,
                               height: geometry.size.height * scale)
                        .scaleEffect(scale)
                        .gesture(
                            MagnificationGesture()
                                .onChanged { value in
                                    scale = lastScale * value
                                }
                                .onEnded { _ in
                                    lastScale = scale
                                    if scale < 1.0 {
                                        withAnimation {
                                            scale = 1.0
                                            lastScale = 1.0
                                        }
                                    }
                                }
                        )
                }
                .frame(width: geometry.size.width, height: geometry.size.height)
            }
            .background(Color.black)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("Done") {
                        dismiss()
                    }
                    .foregroundStyle(.white)
                }
            }
        }
    }
}

// MARK: - Document Viewer Sheet
struct DocumentViewerSheet: View {
    let documentURL: URL
    @Environment(\.dismiss) private var dismiss
    
    var body: some View {
        NavigationView {
            DocumentPreview(url: documentURL)
                .navigationBarTitleDisplayMode(.inline)
                .navigationTitle(documentURL.lastPathComponent)
                .toolbar {
                    ToolbarItem(placement: .navigationBarTrailing) {
                        Button("Done") {
                            dismiss()
                        }
                    }
                }
        }
    }
}

// MARK: - Document Preview
struct DocumentPreview: UIViewControllerRepresentable {
    let url: URL
    
    func makeUIViewController(context: Context) -> QLPreviewController {
        let controller = QLPreviewController()
        controller.dataSource = context.coordinator
        // Start accessing security-scoped resource if needed
        _ = url.startAccessingSecurityScopedResource()
        return controller
    }
    
    func updateUIViewController(_ uiViewController: QLPreviewController, context: Context) {}
    
    func makeCoordinator() -> Coordinator {
        Coordinator(url: url)
    }
    
    static func dismantleUIViewController(_ uiViewController: QLPreviewController, coordinator: Coordinator) {
        // Stop accessing security-scoped resource
        coordinator.url.stopAccessingSecurityScopedResource()
    }
    
    class Coordinator: NSObject, QLPreviewControllerDataSource {
        let url: URL
        
        init(url: URL) {
            self.url = url
        }
        
        func numberOfPreviewItems(in controller: QLPreviewController) -> Int {
            return 1
        }
        
        func previewController(_ controller: QLPreviewController, previewItemAt index: Int) -> QLPreviewItem {
            return url as QLPreviewItem
        }
    }
}

// MARK: - Image Picker
struct ImagePicker: UIViewControllerRepresentable {
    @Binding var selectedImages: [UIImage]
    @Environment(\.dismiss) private var dismiss
    
    func makeUIViewController(context: Context) -> PHPickerViewController {
        var config = PHPickerConfiguration()
        config.selectionLimit = 5
        config.filter = .images
        
        let picker = PHPickerViewController(configuration: config)
        picker.delegate = context.coordinator
        return picker
    }
    
    func updateUIViewController(_ uiViewController: PHPickerViewController, context: Context) {}
    
    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }
    
    class Coordinator: NSObject, PHPickerViewControllerDelegate {
        let parent: ImagePicker
        
        init(_ parent: ImagePicker) {
            self.parent = parent
        }
        
        func picker(_ picker: PHPickerViewController, didFinishPicking results: [PHPickerResult]) {
            parent.dismiss()
            
            for result in results {
                if result.itemProvider.canLoadObject(ofClass: UIImage.self) {
                    result.itemProvider.loadObject(ofClass: UIImage.self) { [weak self] image, error in
                        if let image = image as? UIImage {
                            DispatchQueue.main.async {
                                self?.parent.selectedImages.append(image)
                            }
                        }
                    }
                }
            }
        }
    }
}

// MARK: - Document Picker
struct DocumentPicker: UIViewControllerRepresentable {
    @Binding var selectedDocuments: [URL]
    @Environment(\.dismiss) private var dismiss
    
    func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
        let contentTypes: [UTType] = [
            .pdf,
            .text,
            .plainText,
            .data,
            .png,
            .jpeg,
            .item
        ]
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: contentTypes, asCopy: false)
        picker.allowsMultipleSelection = true
        picker.delegate = context.coordinator
        return picker
    }
    
    func updateUIViewController(_ uiViewController: UIDocumentPickerViewController, context: Context) {}
    
    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }
    
    class Coordinator: NSObject, UIDocumentPickerDelegate {
        let parent: DocumentPicker
        
        init(_ parent: DocumentPicker) {
            self.parent = parent
        }
        
        func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
            // Keep security-scoped resource access for these URLs
            for url in urls {
                // Start accessing - we'll stop when we're done with the file
                // The caller is responsible for managing access
                parent.selectedDocuments.append(url)
            }
            parent.dismiss()
        }
        
        func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
            parent.dismiss()
        }
    }
}

#Preview {
    ContentView()
}
