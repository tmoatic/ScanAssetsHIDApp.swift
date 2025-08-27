import SwiftUI
import CoreImage
import CoreImage.CIFilterBuiltins

// MARK: - Test Data Generator for Barcode Testing

struct TestDataGenerator: View {
    @State private var generatedCodes: [GeneratedCode] = []
    @State private var selectedCodeType: CodeType = .qr
    @State private var inputText = "TEST123456"
    @State private var showGeneratedCode = false
    @State private var selectedCode: GeneratedCode?
    
    enum CodeType: String, CaseIterable, Identifiable {
        case qr = "QR Code"
        case dataMatrix = "DataMatrix"
        case code128 = "Code 128"
        case code39 = "Code 39"
        case ean13 = "EAN-13"
        case ean8 = "EAN-8"
        case pdf417 = "PDF417"
        
        var id: String { rawValue }
        
        var sampleData: String {
            switch self {
            case .qr: return "https://example.com/test"
            case .dataMatrix: return "DM123456789"
            case .code128: return "CODE128TEST"
            case .code39: return "CODE39TEST"
            case .ean13: return "1234567890123"
            case .ean8: return "12345670"
            case .pdf417: return "PDF417TESTDATA"
            }
        }
    }
    
    var body: some View {
        NavigationStack {
            VStack(spacing: 20) {
                // Code Type Selection
                GroupBox("Code Type") {
                    Picker("Code Type", selection: $selectedCodeType) {
                        ForEach(CodeType.allCases) { type in
                            Text(type.rawValue).tag(type)
                        }
                    }
                    .pickerStyle(.segmented)
                    .onChange(of: selectedCodeType) { oldValue, newValue in
                        inputText = newValue.sampleData
                    }
                }
                
                // Input Text
                GroupBox("Code Content") {
                    VStack(alignment: .leading, spacing: 8) {
                        TextField("Enter text for code", text: $inputText)
                            .textFieldStyle(.roundedBorder)
                        
                        Button("Use Sample Data") {
                            inputText = selectedCodeType.sampleData
                        }
                        .font(.caption)
                        .buttonStyle(.bordered)
                    }
                }
                
                // Generate Button
                Button(action: generateCode) {
                    Label("Generate \(selectedCodeType.rawValue)", systemImage: "qrcode")
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                        .padding()
                        .background(Color.blue)
                        .foregroundColor(.white)
                        .clipShape(RoundedRectangle(cornerRadius: 10))
                }
                .disabled(inputText.isEmpty)
                
                // Generated Codes List
                if !generatedCodes.isEmpty {
                    GroupBox("Generated Codes") {
                        ScrollView {
                            LazyVStack(spacing: 12) {
                                ForEach(generatedCodes) { code in
                                    GeneratedCodeRow(code: code) {
                                        selectedCode = code
                                        showGeneratedCode = true
                                    }
                                }
                            }
                        }
                        .frame(maxHeight: 300)
                        
                        Button("Clear All") {
                            generatedCodes.removeAll()
                        }
                        .font(.caption)
                        .buttonStyle(.bordered)
                    }
                }
                
                Spacer()
            }
            .padding()
            .navigationTitle("Test Data Generator")
            .navigationBarTitleDisplayMode(.inline)
            .onAppear {
                inputText = selectedCodeType.sampleData
            }
            .sheet(isPresented: $showGeneratedCode) {
                if let code = selectedCode {
                    GeneratedCodeDetailView(code: code)
                }
            }
        }
    }
    
    private func generateCode() {
        let code = GeneratedCode(
            type: selectedCodeType,
            content: inputText,
            timestamp: Date()
        )
        
        generatedCodes.insert(code, at: 0)
        
        // Keep only last 20 codes
        if generatedCodes.count > 20 {
            generatedCodes = Array(generatedCodes.prefix(20))
        }
        
        print("Generated \(selectedCodeType.rawValue): \(inputText)")
    }
}

// MARK: - Generated Code Row

struct GeneratedCodeRow: View {
    let code: GeneratedCode
    let onTap: () -> Void
    
    var body: some View {
        Button(action: onTap) {
            HStack(spacing: 12) {
                // Code Preview (small)
                if let image = code.generatedImage {
                    Image(uiImage: image)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .frame(width: 60, height: 60)
                        .background(Color.white)
                        .clipShape(RoundedRectangle(cornerRadius: 8))
                } else {
                    RoundedRectangle(cornerRadius: 8)
                        .fill(Color.gray.opacity(0.3))
                        .frame(width: 60, height: 60)
                        .overlay(
                            Image(systemName: "qrcode")
                                .foregroundStyle(.gray)
                        )
                }
                
                VStack(alignment: .leading, spacing: 4) {
                    Text(code.type.rawValue)
                        .font(.headline)
                        .lineLimit(1)
                    
                    Text(code.content)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                    
                    Text(code.timestamp, style: .time)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                
                Spacer()
                
                Image(systemName: "chevron.right")
                    .foregroundStyle(.secondary)
                    .font(.caption)
            }
            .padding(.vertical, 8)
            .padding(.horizontal, 12)
            .background(Color(.secondarySystemBackground))
            .clipShape(RoundedRectangle(cornerRadius: 10))
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Generated Code Detail View

struct GeneratedCodeDetailView: View {
    let code: GeneratedCode
    @Environment(\.dismiss) private var dismiss
    
    var body: some View {
        NavigationStack {
            VStack(spacing: 20) {
                // Large Code Display
                if let image = code.generatedImage {
                    Image(uiImage: image)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .frame(maxWidth: .infinity, maxHeight: 400)
                        .background(Color.white)
                        .clipShape(RoundedRectangle(cornerRadius: 16))
                        .shadow(radius: 10)
                } else {
                    RoundedRectangle(cornerRadius: 16)
                        .fill(Color.gray.opacity(0.3))
                        .frame(height: 400)
                        .overlay(
                            VStack {
                                Image(systemName: "qrcode")
                                    .font(.system(size: 60))
                                    .foregroundStyle(.gray)
                                Text("Failed to generate code")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        )
                }
                
                // Code Information
                GroupBox("Code Details") {
                    VStack(alignment: .leading, spacing: 12) {
                        HStack {
                            Text("Type:")
                            Spacer()
                            Text(code.type.rawValue)
                                .fontWeight(.medium)
                        }
                        
                        HStack {
                            Text("Content:")
                            Spacer()
                                                            Text(code.content)
                                    .font(.system(.body, design: .monospaced))
                                    .textSelection(.enabled)
                        }
                        
                        HStack {
                            Text("Generated:")
                            Spacer()
                            Text(code.timestamp, style: .date)
                        }
                        
                        HStack {
                            Text("Time:")
                            Spacer()
                            Text(code.timestamp, style: .time)
                        }
                    }
                    .font(.caption)
                }
                
                // Action Buttons
                HStack(spacing: 16) {
                    Button("Copy Content") {
                        UIPasteboard.general.string = code.content
                    }
                    .buttonStyle(.borderedProminent)
                    
                    Button("Share") {
                        if let image = code.generatedImage {
                            let activityVC = UIActivityViewController(
                                activityItems: [image, code.content],
                                applicationActivities: nil
                            )
                            
                            if let windowScene = UIApplication.shared.connectedScenes.first as? UIWindowScene,
                               let window = windowScene.windows.first {
                                window.rootViewController?.present(activityVC, animated: true)
                            }
                        }
                    }
                    .buttonStyle(.bordered)
                }
                
                Spacer()
            }
            .padding()
            .navigationTitle("Generated Code")
            .navigationBarTitleDisplayMode(.inline)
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

// MARK: - Generated Code Model

struct GeneratedCode: Identifiable, Hashable {
    let id = UUID()
    let type: TestDataGenerator.CodeType
    let content: String
    let timestamp: Date
    
    var generatedImage: UIImage? {
        generateBarcodeImage()
    }
    
    private func generateBarcodeImage() -> UIImage? {
        let context = CIContext()
        let filter: CIFilter?
        
        switch type {
        case .qr:
            filter = CIFilter.qrCodeGenerator()
            filter?.setValue(content.data(using: .utf8), forKey: "inputMessage")
            filter?.setValue("H", forKey: "inputCorrectionLevel")
            
        case .dataMatrix:
            filter = CIFilter.qrCodeGenerator() // Use QR as fallback for DataMatrix
            filter?.setValue(content.data(using: .utf8), forKey: "inputMessage")
            
        case .code128:
            filter = CIFilter.code128BarcodeGenerator()
            filter?.setValue(content.data(using: .utf8), forKey: "inputMessage")
            
        case .code39:
            filter = CIFilter.code128BarcodeGenerator() // Use Code128 as fallback for Code39
            filter?.setValue(content, forKey: "inputMessage")
            
        case .ean13:
            filter = CIFilter.code128BarcodeGenerator() // Use Code128 as fallback for EAN
            filter?.setValue(content, forKey: "inputMessage")
            
        case .ean8:
            filter = CIFilter.code128BarcodeGenerator() // Use Code128 as fallback for EAN
            filter?.setValue(content, forKey: "inputMessage")
            
        case .pdf417:
            filter = CIFilter.qrCodeGenerator() // Use QR as fallback for PDF417
            filter?.setValue(content.data(using: .utf8), forKey: "inputMessage")
        }
        
        guard let filter = filter,
              let outputImage = filter.outputImage else { return nil }
        
        // Scale the image for better quality
        let transform = CGAffineTransform(scaleX: 10, y: 10)
        let scaledImage = outputImage.transformed(by: transform)
        
        guard let cgImage = context.createCGImage(scaledImage, from: scaledImage.extent) else {
            return nil
        }
        
        return UIImage(cgImage: cgImage)
    }
}
