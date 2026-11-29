import UIKit

final class ClipKeyboardCell: UITableViewCell {
    static let reuseID = "ClipKeyboardCell"

    var onPinToggle: (() -> Void)?

    private let cardView = UIView()
    private let iconView = UIImageView()
    private let previewLabel = UILabel()
    private let metaLabel = UILabel()
    private let pinButton = UIButton(type: .system)

    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)
        setupUI()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func setupUI() {
        backgroundColor = .clear
        contentView.backgroundColor = .clear
        selectionStyle = .none

        cardView.translatesAutoresizingMaskIntoConstraints = false
        cardView.backgroundColor = UIColor.secondarySystemBackground
        cardView.layer.cornerRadius = 10
        cardView.layer.masksToBounds = true
        contentView.addSubview(cardView)

        iconView.translatesAutoresizingMaskIntoConstraints = false
        iconView.contentMode = .scaleAspectFit
        iconView.tintColor = .systemBlue

        previewLabel.translatesAutoresizingMaskIntoConstraints = false
        previewLabel.font = .systemFont(ofSize: 14, weight: .regular)
        previewLabel.numberOfLines = 2
        previewLabel.textColor = .label

        metaLabel.translatesAutoresizingMaskIntoConstraints = false
        metaLabel.font = .systemFont(ofSize: 11, weight: .medium)
        metaLabel.textColor = .secondaryLabel

        pinButton.translatesAutoresizingMaskIntoConstraints = false
        pinButton.addTarget(self, action: #selector(pinTapped), for: .touchUpInside)

        cardView.addSubview(iconView)
        cardView.addSubview(previewLabel)
        cardView.addSubview(metaLabel)
        cardView.addSubview(pinButton)

        NSLayoutConstraint.activate([
            cardView.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 3),
            cardView.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -3),
            cardView.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 8),
            cardView.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -8),

            iconView.leadingAnchor.constraint(equalTo: cardView.leadingAnchor, constant: 10),
            iconView.centerYAnchor.constraint(equalTo: cardView.centerYAnchor),
            iconView.widthAnchor.constraint(equalToConstant: 18),
            iconView.heightAnchor.constraint(equalToConstant: 18),

            pinButton.trailingAnchor.constraint(equalTo: cardView.trailingAnchor, constant: -8),
            pinButton.centerYAnchor.constraint(equalTo: cardView.centerYAnchor),
            pinButton.widthAnchor.constraint(equalToConstant: 30),
            pinButton.heightAnchor.constraint(equalToConstant: 30),

            previewLabel.topAnchor.constraint(equalTo: cardView.topAnchor, constant: 8),
            previewLabel.leadingAnchor.constraint(equalTo: iconView.trailingAnchor, constant: 10),
            previewLabel.trailingAnchor.constraint(equalTo: pinButton.leadingAnchor, constant: -6),

            metaLabel.topAnchor.constraint(equalTo: previewLabel.bottomAnchor, constant: 3),
            metaLabel.leadingAnchor.constraint(equalTo: previewLabel.leadingAnchor),
            metaLabel.trailingAnchor.constraint(equalTo: previewLabel.trailingAnchor),
            metaLabel.bottomAnchor.constraint(equalTo: cardView.bottomAnchor, constant: -8)
        ])
    }

    func configure(with item: ClipboardItem) {
        iconView.image = UIImage(systemName: item.kind.systemImage)
        iconView.tintColor = item.kind == .link ? .systemBlue : .systemIndigo
        previewLabel.text = item.previewText
        metaLabel.text = "\(item.kind.label) • \(item.relativeDateText)"

        let pinImageName = item.isPinned ? "pin.fill" : "pin"
        pinButton.setImage(UIImage(systemName: pinImageName), for: .normal)
        pinButton.tintColor = item.isPinned ? .systemOrange : .tertiaryLabel
    }

    @objc private func pinTapped() {
        onPinToggle?()
    }
}
