import UIKit
import UniformTypeIdentifiers

final class ShareViewController: UIViewController {
    private let titleField = UITextField()
    private let previewLabel = UILabel()
    private let saveButton = UIButton(type: .system)
    private let cancelButton = UIButton(type: .system)
    private let activity = UIActivityIndicatorView(style: .medium)

    private var extractedText: String?
    private var extractedURL: String?
    private var extractedImageData: Data?
    private var sourceApp: String?

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground
        setupUI()
        loadSharedContent()
    }

    private func setupUI() {
        let stack = UIStackView()
        stack.axis = .vertical
        stack.spacing = 16
        stack.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(stack)

        let heading = UILabel()
        heading.text = "Save to Sift"
        heading.font = .preferredFont(forTextStyle: .title2)
        heading.accessibilityTraits = .header

        previewLabel.numberOfLines = 6
        previewLabel.font = .preferredFont(forTextStyle: .body)
        previewLabel.textColor = .secondaryLabel
        previewLabel.text = "Loading…"

        titleField.placeholder = "Optional title"
        titleField.borderStyle = .roundedRect
        titleField.accessibilityLabel = "Optional title"

        saveButton.setTitle("Save to Sift", for: .normal)
        saveButton.titleLabel?.font = .preferredFont(forTextStyle: .headline)
        saveButton.addTarget(self, action: #selector(saveTapped), for: .touchUpInside)
        saveButton.accessibilityLabel = "Save to Sift"

        cancelButton.setTitle("Cancel", for: .normal)
        cancelButton.addTarget(self, action: #selector(cancelTapped), for: .touchUpInside)

        activity.hidesWhenStopped = true

        [heading, previewLabel, titleField, saveButton, cancelButton, activity].forEach { stack.addArrangedSubview($0) }

        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: view.layoutMarginsGuide.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: view.layoutMarginsGuide.trailingAnchor),
            stack.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 24)
        ])
    }

    private func loadSharedContent() {
        sourceApp = extensionContext?.inputItems
            .compactMap { ($0 as? NSExtensionItem)?.userInfo?["NSExtensionSourceAppBundleIdentifier"] as? String }
            .first

        guard let items = extensionContext?.inputItems as? [NSExtensionItem] else {
            previewLabel.text = "Nothing to share."
            return
        }

        let group = DispatchGroup()
        for item in items {
            guard let attachments = item.attachments else { continue }
            for provider in attachments {
                if provider.hasItemConformingToTypeIdentifier(UTType.url.identifier) {
                    group.enter()
                    provider.loadItem(forTypeIdentifier: UTType.url.identifier, options: nil) { [weak self] data, _ in
                        defer { group.leave() }
                        if let url = data as? URL {
                            self?.extractedURL = url.absoluteString
                        } else if let url = data as? String {
                            self?.extractedURL = url
                        }
                    }
                }
                if provider.hasItemConformingToTypeIdentifier(UTType.plainText.identifier) {
                    group.enter()
                    provider.loadItem(forTypeIdentifier: UTType.plainText.identifier, options: nil) { [weak self] data, _ in
                        defer { group.leave() }
                        if let text = data as? String {
                            self?.extractedText = text
                        }
                    }
                }
                if provider.hasItemConformingToTypeIdentifier(UTType.image.identifier) {
                    group.enter()
                    provider.loadItem(forTypeIdentifier: UTType.image.identifier, options: nil) { [weak self] data, _ in
                        defer { group.leave() }
                        if let image = data as? UIImage, let jpeg = image.jpegData(compressionQuality: 0.85) {
                            self?.extractedImageData = jpeg
                        } else if let url = data as? URL, let fileData = try? Data(contentsOf: url) {
                            self?.extractedImageData = fileData
                        } else if let data = data as? Data {
                            self?.extractedImageData = data
                        }
                    }
                }
            }
        }

        group.notify(queue: .main) { [weak self] in
            self?.updatePreview()
        }
    }

    private func updatePreview() {
        var parts: [String] = []
        if let url = extractedURL { parts.append(url) }
        if let text = extractedText { parts.append(text) }
        if extractedImageData != nil { parts.append("1 image attached") }
        previewLabel.text = parts.isEmpty ? "No supported content found." : parts.joined(separator: "\n\n")
        saveButton.isEnabled = !parts.isEmpty
    }

    @objc private func saveTapped() {
        activity.startAnimating()
        saveButton.isEnabled = false

        Task {
            do {
                var imageFilename: String?
                if let imageData = extractedImageData, let media = ShareAppGroup.sharedMediaURL {
                    let name = "\(UUID().uuidString).jpg"
                    let url = media.appendingPathComponent(name)
                    try imageData.write(to: url, options: [.atomic])
                    imageFilename = name
                }

                let hint: String
                if extractedImageData != nil {
                    hint = "sharedImage"
                } else if extractedURL != nil && (extractedText == nil || extractedText?.isEmpty == true) {
                    hint = "url"
                } else if sourceApp?.contains("mobilenotes") == true || sourceApp?.contains("notes") == true {
                    hint = "note"
                } else {
                    hint = "sharedText"
                }

                let payload = SharePayload(
                    sourceApplication: sourceApp,
                    title: titleField.text?.isEmpty == false ? titleField.text : nil,
                    text: extractedText,
                    urlString: extractedURL,
                    imageFilename: imageFilename,
                    sourceTypeHint: hint
                )
                try ShareAppGroup.writePayload(payload)
                await MainActor.run {
                    self.extensionContext?.completeRequest(returningItems: nil)
                }
            } catch {
                await MainActor.run {
                    self.activity.stopAnimating()
                    self.saveButton.isEnabled = true
                    self.previewLabel.text = "Could not save. Check App Group configuration."
                }
            }
        }
    }

    @objc private func cancelTapped() {
        extensionContext?.cancelRequest(withError: NSError(domain: "SiftShare", code: 0))
    }
}
