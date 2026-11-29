import Combine
import UIKit

final class KeyboardViewController: UIInputViewController {
    private let store = ClipboardStore.shared
    private var cancellables = Set<AnyCancellable>()

    private var selectedFilter: ClipFilter = .all
    private var displayedItems: [ClipboardItem] = []

    private let filterControl = UISegmentedControl(items: ClipFilter.allCases.map { $0.rawValue })
    private let captureButton = UIButton(type: .system)
    private let globeButton = UIButton(type: .system)
    private let statusBanner = UILabel()
    private let emptyLabel = UILabel()
    private let tableView = UITableView(frame: .zero, style: .plain)

    private let spaceButton = UIButton(type: .system)
    private let pasteCurrentButton = UIButton(type: .system)
    private let returnButton = UIButton(type: .system)
    private let backspaceButton = UIButton(type: .system)

    private var heightConstraint: NSLayoutConstraint?
    private var backspaceTimer: Timer?

    override func viewDidLoad() {
        super.viewDidLoad()
        setupViews()
        bindStore()
        refreshDisplayedItems()
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        store.reloadFromDiskSync()
        updatePreferredHeight()

        if !hasFullAccess {
            showBanner("Activa 'Permitir acceso completo' en Ajustes → Teclado para sincronizar el historial.", isWarning: true)
        } else if store.autoCaptureOnKeyboard {
            let outcome = store.captureFromPasteboard(source: "Teclado")
            switch outcome {
            case .captured:
                showBanner("Nuevo elemento capturado automáticamente", isWarning: false)
            case .bumped:
                showBanner("Portapapeles actualizado", isWarning: false)
            case .unchanged, .emptyOrDenied:
                hideBannerIfNotWarning()
            }
        } else {
            hideBannerIfNotWarning()
        }

        refreshDisplayedItems()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        updatePreferredHeight(for: view.bounds.size)
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        stopBackspaceRepeat()
    }

    override func viewWillTransition(to size: CGSize, with coordinator: UIViewControllerTransitionCoordinator) {
        super.viewWillTransition(to: size, with: coordinator)
        coordinator.animate(alongsideTransition: { [weak self] _ in
            self?.updatePreferredHeight(for: size)
        })
    }

    override func textDidChange(_ textInput: UITextInput?) {
        super.textDidChange(textInput)
        updateKeyboardAppearance()
    }

    // MARK: - Setup

    private func setupViews() {
        view.backgroundColor = .systemGroupedBackground

        let constraint = view.heightAnchor.constraint(equalToConstant: preferredKeyboardHeight(for: view.bounds.size))
        constraint.priority = UILayoutPriority(999)
        constraint.isActive = true
        heightConstraint = constraint

        // Top toolbar
        let topBar = UIStackView()
        topBar.translatesAutoresizingMaskIntoConstraints = false
        topBar.axis = .horizontal
        topBar.spacing = 8
        topBar.alignment = .center

        filterControl.selectedSegmentIndex = 0
        filterControl.addTarget(self, action: #selector(filterChanged), for: .valueChanged)

        if #available(iOS 15.0, *) {
            var captureConfig = UIButton.Configuration.tinted()
            captureConfig.title = "Capturar"
            captureConfig.image = UIImage(systemName: "arrow.down.doc.fill")
            captureConfig.imagePadding = 4
            captureConfig.cornerStyle = .medium
            captureConfig.buttonSize = .small
            captureButton.configuration = captureConfig

            var globeConfig = UIButton.Configuration.gray()
            globeConfig.image = UIImage(systemName: "globe")
            globeConfig.cornerStyle = .medium
            globeConfig.buttonSize = .small
            globeButton.configuration = globeConfig
        } else {
            captureButton.setImage(UIImage(systemName: "arrow.down.doc.fill"), for: .normal)
            captureButton.setTitle(" Capturar", for: .normal)
            captureButton.titleLabel?.font = .systemFont(ofSize: 12, weight: .semibold)
            captureButton.backgroundColor = UIColor.systemBlue.withAlphaComponent(0.14)
            captureButton.layer.cornerRadius = 8
            captureButton.widthAnchor.constraint(greaterThanOrEqualToConstant: 86).isActive = true
            captureButton.heightAnchor.constraint(equalToConstant: 30).isActive = true

            globeButton.setImage(UIImage(systemName: "globe"), for: .normal)
            globeButton.backgroundColor = .secondarySystemBackground
            globeButton.layer.cornerRadius = 8
            globeButton.widthAnchor.constraint(equalToConstant: 34).isActive = true
            globeButton.heightAnchor.constraint(equalToConstant: 30).isActive = true
        }
        captureButton.addTarget(self, action: #selector(captureTapped), for: .touchUpInside)
        if needsInputModeSwitchKey {
            globeButton.addTarget(self, action: #selector(handleInputModeList(from:with:)), for: .allTouchEvents)
        } else {
            globeButton.addTarget(self, action: #selector(switchKeyboardTapped), for: .touchUpInside)
        }

        topBar.addArrangedSubview(filterControl)
        topBar.addArrangedSubview(captureButton)
        topBar.addArrangedSubview(globeButton)

        captureButton.setContentHuggingPriority(.required, for: .horizontal)
        globeButton.setContentHuggingPriority(.required, for: .horizontal)

        // Status banner
        statusBanner.translatesAutoresizingMaskIntoConstraints = false
        statusBanner.font = .systemFont(ofSize: 11, weight: .medium)
        statusBanner.textAlignment = .center
        statusBanner.numberOfLines = 2
        statusBanner.isHidden = true

        // Table View
        tableView.translatesAutoresizingMaskIntoConstraints = false
        tableView.backgroundColor = .clear
        tableView.separatorStyle = .none
        tableView.rowHeight = UITableView.automaticDimension
        tableView.estimatedRowHeight = 64
        tableView.dataSource = self
        tableView.delegate = self
        tableView.register(ClipKeyboardCell.self, forCellReuseIdentifier: ClipKeyboardCell.reuseID)

        emptyLabel.translatesAutoresizingMaskIntoConstraints = false
        emptyLabel.text = "No hay elementos guardados.\nCopia algo y pulsa Capturar."
        emptyLabel.font = .systemFont(ofSize: 13, weight: .medium)
        emptyLabel.textColor = .secondaryLabel
        emptyLabel.textAlignment = .center
        emptyLabel.numberOfLines = 0
        emptyLabel.isHidden = true

        // Bottom bar
        let bottomBar = UIStackView()
        bottomBar.translatesAutoresizingMaskIntoConstraints = false
        bottomBar.axis = .horizontal
        bottomBar.spacing = 6
        bottomBar.distribution = .fillProportionally

        configureActionButton(pasteCurrentButton, title: "Pegar actual", systemImage: "doc.on.clipboard")
        pasteCurrentButton.addTarget(self, action: #selector(pasteCurrentTapped), for: .touchUpInside)

        configureActionButton(spaceButton, title: "Espacio", systemImage: nil)
        spaceButton.addTarget(self, action: #selector(spaceTapped), for: .touchUpInside)

        configureActionButton(returnButton, title: "Intro", systemImage: "return")
        returnButton.addTarget(self, action: #selector(returnTapped), for: .touchUpInside)

        configureActionButton(backspaceButton, title: nil, systemImage: "delete.left")
        backspaceButton.addTarget(self, action: #selector(backspaceTapped), for: .touchUpInside)
        let longPress = UILongPressGestureRecognizer(target: self, action: #selector(backspaceLongPressed(_:)))
        longPress.minimumPressDuration = 0.35
        backspaceButton.addGestureRecognizer(longPress)

        bottomBar.addArrangedSubview(pasteCurrentButton)
        bottomBar.addArrangedSubview(spaceButton)
        bottomBar.addArrangedSubview(returnButton)
        bottomBar.addArrangedSubview(backspaceButton)

        view.addSubview(topBar)
        view.addSubview(statusBanner)
        view.addSubview(tableView)
        view.addSubview(emptyLabel)
        view.addSubview(bottomBar)

        NSLayoutConstraint.activate([
            topBar.topAnchor.constraint(equalTo: view.topAnchor, constant: 8),
            topBar.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 8),
            topBar.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -8),

            statusBanner.topAnchor.constraint(equalTo: topBar.bottomAnchor, constant: 4),
            statusBanner.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 12),
            statusBanner.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -12),

            tableView.topAnchor.constraint(equalTo: statusBanner.bottomAnchor, constant: 4),
            tableView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            tableView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            tableView.bottomAnchor.constraint(equalTo: bottomBar.topAnchor, constant: -6),

            emptyLabel.centerXAnchor.constraint(equalTo: tableView.centerXAnchor),
            emptyLabel.centerYAnchor.constraint(equalTo: tableView.centerYAnchor),
            emptyLabel.leadingAnchor.constraint(greaterThanOrEqualTo: view.leadingAnchor, constant: 24),
            emptyLabel.trailingAnchor.constraint(lessThanOrEqualTo: view.trailingAnchor, constant: -24),

            bottomBar.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 8),
            bottomBar.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -8),
            bottomBar.bottomAnchor.constraint(equalTo: view.bottomAnchor, constant: -8),
            bottomBar.heightAnchor.constraint(equalToConstant: 36)
        ])

        updateKeyboardAppearance()
    }

    private func configureActionButton(_ button: UIButton, title: String?, systemImage: String?) {
        if #available(iOS 15.0, *) {
            var config = UIButton.Configuration.filled()
            config.baseBackgroundColor = .secondarySystemBackground
            config.baseForegroundColor = .label
            config.cornerStyle = .medium
            config.buttonSize = .small
            config.imagePadding = 4
            if let title = title {
                config.title = title
            }
            if let systemImage = systemImage {
                config.image = UIImage(systemName: systemImage)
            }
            button.configuration = config
        } else {
            button.backgroundColor = .secondarySystemBackground
            button.tintColor = .label
            button.setTitleColor(.label, for: .normal)
            button.titleLabel?.font = .systemFont(ofSize: 12, weight: .semibold)
            button.layer.cornerRadius = 8
            if let systemImage = systemImage {
                button.setImage(UIImage(systemName: systemImage), for: .normal)
            }
            if let title = title {
                let prefix = systemImage == nil ? "" : " "
                button.setTitle(prefix + title, for: .normal)
            }
        }
    }

    private func preferredKeyboardHeight(for size: CGSize) -> CGFloat {
        if traitCollection.userInterfaceIdiom == .pad {
            return 340
        }
        let isLandscape = size.width > size.height && size.width > 430
        if isLandscape {
            return 175
        }
        // Compact portrait width (e.g. 375pt on iPhone 7) uses a balanced 255pt height
        return size.width > 0 && size.width <= 375 ? 255 : 290
    }

    private func updatePreferredHeight(for size: CGSize? = nil) {
        let targetSize = size ?? view.bounds.size
        heightConstraint?.constant = preferredKeyboardHeight(for: targetSize)
    }

    private func bindStore() {
        store.$items
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                self?.refreshDisplayedItems()
            }
            .store(in: &cancellables)
    }

    private func refreshDisplayedItems() {
        displayedItems = store.filteredItems(filter: selectedFilter, query: "")
        emptyLabel.isHidden = !displayedItems.isEmpty
        tableView.reloadData()
    }

    private func updateKeyboardAppearance() {
        let isDark = textDocumentProxy.keyboardAppearance == .dark
        overrideUserInterfaceStyle = isDark ? .dark : .unspecified
    }

    // MARK: - Actions

    @objc private func filterChanged() {
        let index = filterControl.selectedSegmentIndex
        let filters = ClipFilter.allCases
        if index >= 0 && index < filters.count {
            selectedFilter = filters[index]
            refreshDisplayedItems()
        }
    }

    @objc private func captureTapped() {
        let outcome = store.captureFromPasteboard(source: "Teclado", force: true)
        switch outcome {
        case .captured:
            triggerHaptic()
            showBanner("Capturado al historial", isWarning: false)
        case .bumped:
            triggerHaptic()
            showBanner("Ya existía — movido arriba", isWarning: false)
        case .unchanged, .emptyOrDenied:
            showBanner("Portapapeles vacío o sin permiso", isWarning: true)
        }
        refreshDisplayedItems()
    }

    @objc private func switchKeyboardTapped() {
        advanceToNextInputMode()
    }

    @objc private func pasteCurrentTapped() {
        let pasteboard = UIPasteboard.general
        if let text = pasteboard.string, !text.isEmpty {
            textDocumentProxy.insertText(text)
            store.captureFromPasteboard(source: "Teclado", force: false)
            triggerHaptic()
            showBanner("Pegado directo", isWarning: false)
        } else {
            showBanner("No hay texto en el portapapeles", isWarning: true)
        }
    }

    @objc private func spaceTapped() {
        textDocumentProxy.insertText(" ")
    }

    @objc private func returnTapped() {
        textDocumentProxy.insertText("\n")
    }

    @objc private func backspaceTapped() {
        textDocumentProxy.deleteBackward()
    }

    @objc private func backspaceLongPressed(_ gesture: UILongPressGestureRecognizer) {
        switch gesture.state {
        case .began:
            stopBackspaceRepeat()
            backspaceTimer = Timer.scheduledTimer(withTimeInterval: 0.09, repeats: true) { [weak self] _ in
                self?.textDocumentProxy.deleteBackward()
            }
        case .ended, .cancelled, .failed:
            stopBackspaceRepeat()
        default:
            break
        }
    }

    private func stopBackspaceRepeat() {
        backspaceTimer?.invalidate()
        backspaceTimer = nil
    }

    private func triggerHaptic() {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }

    private func showBanner(_ text: String, isWarning: Bool) {
        statusBanner.text = text
        statusBanner.textColor = isWarning ? .systemOrange : .systemGreen
        statusBanner.isHidden = false

        if !isWarning {
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) { [weak self] in
                guard let self = self, self.statusBanner.text == text else { return }
                self.statusBanner.isHidden = true
            }
        }
    }

    private func hideBannerIfNotWarning() {
        if statusBanner.textColor != .systemOrange {
            statusBanner.isHidden = true
        }
    }
}

// MARK: - UITableViewDataSource & UITableViewDelegate

extension KeyboardViewController: UITableViewDataSource, UITableViewDelegate {
    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        displayedItems.count
    }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        guard let cell = tableView.dequeueReusableCell(
            withIdentifier: ClipKeyboardCell.reuseID,
            for: indexPath
        ) as? ClipKeyboardCell else {
            return UITableViewCell()
        }

        let item = displayedItems[indexPath.row]
        cell.configure(with: item)
        cell.onPinToggle = { [weak self] in
            self?.store.togglePin(item)
            self?.triggerHaptic()
        }
        return cell
    }

    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        let item = displayedItems[indexPath.row]
        textDocumentProxy.insertText(item.text)
        triggerHaptic()
        showBanner("Insertado", isWarning: false)
    }

    func tableView(
        _ tableView: UITableView,
        trailingSwipeActionsConfigurationForRowAt indexPath: IndexPath
    ) -> UISwipeActionsConfiguration? {
        let item = displayedItems[indexPath.row]
        let deleteAction = UIContextualAction(style: .destructive, title: "Borrar") { [weak self] _, _, done in
            self?.store.delete(item)
            done(true)
        }
        return UISwipeActionsConfiguration(actions: [deleteAction])
    }
}
