import SwiftUI
import UIKit

/// The renderer consumes saved learning state. Scrolling changes only the camera.
struct LearningRouteSceneConfiguration: Equatable {
    var countryCode: String
    var stageCount: Int
    var currentStageIndex: Int
    var completedStageIndices: Set<Int>
    var dueStageIndices: Set<Int>
    var isDark: Bool
    var reduceMotion: Bool
    var isActive: Bool
    var stageAccessibilityLabels: [String] = []
    var focusStageIndex: Int? = nil
    var focusToken: Int = 0
    var bottomOverlayInset: Double = 160
    var stageMapLabels: [String] = []
    var animationToken: Int = 0
}

struct LearningRouteCameraPosition: Equatable {
    var cameraProgress: Double
    var isCarVisible: Bool
    var isUserDriven: Bool = false
}

struct LearningRouteScene: View {
    let configuration: LearningRouteSceneConfiguration
    var recenterToken: Int = 0
    var onCheckpoint: (Int) -> Void = { _ in }
    var onCameraPosition: (LearningRouteCameraPosition) -> Void = { _ in }
    @State private var landmark: RouteLandmark?

    var body: some View {
        var activeConfiguration = configuration
        activeConfiguration.isActive = configuration.isActive && landmark == nil
        return LearningRouteMapRepresentable(configuration: activeConfiguration,
            recenterToken: recenterToken, onCheckpoint: onCheckpoint,
            onCameraPosition: onCameraPosition, onLandmark: { landmark = RouteLandmark.find($0) })
            .sheet(item: $landmark) { RouteLandmarkSheet(landmark: $0) }
            .onChange(of: configuration.countryCode) { _, _ in landmark = nil }
            .onDisappear { landmark = nil }
    }
}

private struct LearningRouteMapRepresentable: UIViewRepresentable {
    let configuration: LearningRouteSceneConfiguration
    var recenterToken: Int = 0
    var onCheckpoint: (Int) -> Void = { _ in }
    var onCameraPosition: (LearningRouteCameraPosition) -> Void = { _ in }

    var onLandmark: (String) -> Void = { _ in }

    func makeUIView(context: Context) -> LearningRouteDioramaView {
        let view = LearningRouteDioramaView(frame: .zero)
        view.onCheckpoint = onCheckpoint
        view.onCameraPosition = onCameraPosition
        view.onLandmark = onLandmark
        view.configure(configuration, recenterToken: recenterToken)
        return view
    }

    func updateUIView(_ view: LearningRouteDioramaView, context: Context) {
        view.onCheckpoint = onCheckpoint
        view.onCameraPosition = onCameraPosition
        view.onLandmark = onLandmark
        view.configure(configuration, recenterToken: recenterToken)
    }

    static func dismantleUIView(_ view: LearningRouteDioramaView, coordinator: ()) { view.tearDown() }
}

/// A Cycles-rendered 3D city with native scrolling, progress, checkpoints and an animated car.
/// Every overlay uses the projection exported by the same camera that rendered the city.
@MainActor final class LearningRouteDioramaView: UIView, UIScrollViewDelegate {
    private let scrollView = UIScrollView()
    private let content = UIView()
    private let city = UIImageView()
    private let nightTint = UIView()
    private let progressView = UIView()
    private let progressGlow = CAShapeLayer()
    private let progressLine = CAShapeLayer()
    private let progressMarkings = CAShapeLayer()
    private let progressFade = CAGradientLayer()
    private let car = UIImageView()
    private let placeholder = UILabel()
    private var checkpoints: [Int: RouteCheckpointButton] = [:]
    private var captions: [Int: UILabel] = [:]
    private var landmarkButtons: [String: UIButton] = [:]
    private var configuration: LearningRouteSceneConfiguration?
    private var projection: RouteCityProjection?
    private var recenterToken = 0
    private var carDistance = 8.6
    private var carTravel: RouteMapTravel?
    private var cameraTravel: RouteMapTravel?
    private var displayLink: CADisplayLink?
    private var lastTimestamp: CFTimeInterval = 0
    private var pendingFocusDistance: Double?
    private var lastFocusedDistance: Double?
    private var contentDimensions = CGSize.zero
    private var renderedDimensions = CGSize.zero
    private var cityCropTop: CGFloat = 0
    private var viewportDimensions = CGSize.zero
    private var lastCameraReport: LearningRouteCameraPosition?
    private var lastSpriteIndex = -1
    private var applicationIsActive = true
    private var cameraWasUserDriven = false
    private var isSettingCameraOffset = false
    private var disposed = false
    #if DEBUG && targetEnvironment(simulator)
    private var didScheduleScrollProbe = false
    #endif
    var onCheckpoint: (Int) -> Void = { _ in }
    var onCameraPosition: (LearningRouteCameraPosition) -> Void = { _ in }

    var onLandmark: (String) -> Void = { _ in }

    override init(frame: CGRect) {
        super.init(frame: frame)
        clipsToBounds = true
        backgroundColor = UIColor(red: 0.92, green: 0.92, blue: 0.86, alpha: 1)
        scrollView.delegate = self
        scrollView.showsVerticalScrollIndicator = false
        scrollView.showsHorizontalScrollIndicator = false
        scrollView.alwaysBounceVertical = false
        scrollView.bounces = false
        content.clipsToBounds = true
        scrollView.contentInsetAdjustmentBehavior = .never
        scrollView.decelerationRate = .normal
        addSubview(scrollView)
        scrollView.addSubview(content)
        city.contentMode = .scaleToFill
        city.isAccessibilityElement = false
        content.addSubview(city)
        nightTint.isUserInteractionEnabled = false
        nightTint.backgroundColor = .black
        content.addSubview(nightTint)
        progressView.isUserInteractionEnabled = false
        content.addSubview(progressView)
        for layer in [progressGlow, progressLine] {
            layer.fillColor = UIColor.clear.cgColor
            layer.lineCap = .round
            layer.lineJoin = .round
            progressView.layer.addSublayer(layer)
        }
        progressGlow.strokeColor = UIColor(red: 0.05, green: 0.42, blue: 1, alpha: 0.20).cgColor
        progressGlow.shadowColor = UIColor.systemBlue.cgColor
        progressGlow.shadowOpacity = 0.45
        progressGlow.shadowRadius = 4
        progressGlow.shadowOffset = .zero
        progressLine.strokeColor = UIColor(red: 0.05, green: 0.43, blue: 1, alpha: 0.48).cgColor
        progressMarkings.fillColor = UIColor.clear.cgColor
        progressMarkings.strokeColor = UIColor.white.withAlphaComponent(0.88).cgColor
        progressMarkings.lineWidth = 0.8
        progressMarkings.lineDashPattern = [5.4, 3.2]
        progressView.layer.addSublayer(progressMarkings)
        progressFade.colors = [UIColor.clear.cgColor, UIColor.black.cgColor, UIColor.black.cgColor, UIColor.clear.cgColor]
        progressView.layer.mask = progressFade
        car.contentMode = .scaleAspectFit
        car.isAccessibilityElement = false
        content.addSubview(car)
        placeholder.text = rwText("Готовим карту маршрута…")
        placeholder.font = .preferredFont(forTextStyle: .body)
        placeholder.textColor = .secondaryLabel
        placeholder.textAlignment = .center
        placeholder.numberOfLines = 0
        placeholder.adjustsFontForContentSizeCategory = true
        addSubview(placeholder)
        accessibilityContainerType = .semanticGroup
        NotificationCenter.default.addObserver(self, selector: #selector(applicationBecameInactive), name: UIApplication.willResignActiveNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(applicationBecameActive), name: UIApplication.didBecomeActiveNotification, object: nil)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window == nil { stopAnimations(finish: true) }
        else { resumeAnimationsIfNeeded(); reportCameraPosition() }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        scrollView.frame = bounds
        placeholder.frame = bounds.insetBy(dx: 32, dy: 40)
        // SwiftUI can propose a width before the representable receives its actual height.
        // Such a layout must not consume focus or clamp the scroll position to the image end.
        guard let projection, bounds.width > 0, bounds.height > 1 else { return }
        let renderedHeight = bounds.width * CGFloat(projection.imageHeight) / CGFloat(max(1, projection.imageWidth))
        renderedDimensions = CGSize(width: bounds.width, height: renderedHeight)
        // The exported image includes authoring margins beyond the usable road.
        // Physically crop scroll content so dragging, deceleration and accessibility
        // cannot reveal cut road ends or empty render borders.
        let first = stagePosition(0)
        let last = stagePosition(max(0, (configuration?.stageCount ?? 1) - 1))
        let safeTop = CGFloat(projection.sample(at: min(projection.routeEnd - 14, last + 22))?.y ?? 0) * renderedHeight
        let safeBottom = CGFloat(projection.sample(at: max(projection.routeStart + 10, first - 36))?.y ?? 1) * renderedHeight
        cityCropTop = max(0, min(safeTop, safeBottom - bounds.height))
        let cropBottom = min(renderedHeight, max(safeBottom, cityCropTop + bounds.height))
        // UIScrollView snaps offsets to physical pixels. Align the content extent too,
        // so an accessibility scroll at the lower limit does not report phantom movement.
        let scale = max(1, window?.screen.scale ?? traitCollection.displayScale)
        let contentHeight = floor((cropBottom - cityCropTop) * scale) / scale
        let dimensions = CGSize(width: bounds.width, height: contentHeight)
        let sizeChanged = dimensions != contentDimensions || bounds.size != viewportDimensions
        let previousProgress = scrollView.contentOffset.y / max(1, contentDimensions.height - viewportDimensions.height)
        let wasUserDriven = cameraWasUserDriven
        contentDimensions = dimensions
        viewportDimensions = bounds.size
        content.frame = CGRect(origin: .zero, size: dimensions)
        scrollView.contentSize = dimensions
        city.frame = CGRect(x: 0, y: -cityCropTop, width: renderedDimensions.width, height: renderedDimensions.height)
        for view in [nightTint, progressView] { view.frame = content.bounds }
        progressGlow.frame = content.bounds
        progressLine.frame = content.bounds
        progressMarkings.frame = content.bounds
        updateCheckpointPositions()
        updateLandmarkPositions()
        updateCarAndProgress()
        if let distance = pendingFocusDistance {
            pendingFocusDistance = nil
            setCameraOffset(cameraOffset(for: distance))
        } else if sizeChanged {
            stopAnimations(finish: true)
            if !wasUserDriven, let distance = lastFocusedDistance {
                setCameraOffset(cameraOffset(for: distance))
            } else {
                setCameraOffset(clampedOffset(previousProgress * max(0, dimensions.height - bounds.height)))
                cameraWasUserDriven = wasUserDriven
            }
        }
        reportCameraPosition()
        #if DEBUG && targetEnvironment(simulator)
        scheduleScrollBoundaryProbeIfRequested()
        #endif
    }

    func configure(_ next: LearningRouteSceneConfiguration, recenterToken: Int) {
        guard !disposed else { return }
        let old = configuration
        configuration = next
        if old?.isActive != next.isActive { lastCameraReport = nil }
        let rebuilding = old == nil || old?.countryCode != next.countryCode || old?.stageCount != next.stageCount
        if rebuilding {
            stopAnimations(finish: false)
            projection = RouteCityAssets.projection(country: next.countryCode)
            city.image = RouteCityAssets.city(country: next.countryCode)
            contentDimensions = .zero
            viewportDimensions = .zero
            lastSpriteIndex = -1
            for button in checkpoints.values { button.removeFromSuperview() }
            for caption in captions.values { caption.removeFromSuperview() }
            checkpoints.removeAll()
            captions.removeAll()
            carDistance = progressPosition(next)
            let initialFocus = next.focusStageIndex.flatMap { index -> Int? in
                index >= 0 && index < next.stageCount ? index : nil
            } ?? currentIndex
            pendingFocusDistance = stagePosition(initialFocus)
            lastFocusedDistance = pendingFocusDistance
            createCheckpointButtons()
            createLandmarkButtons()
            lastCameraReport = nil
            setNeedsLayout()
        } else if let old, progressPosition(old) != progressPosition(next) {
            let destination = progressPosition(next)
            if next.animationToken != old.animationToken, !next.reduceMotion, next.isActive, destination > progressPosition(old) {
                carTravel = RouteMapTravel(from: carDistance, to: destination, duration: min(2.5, max(0.85, abs(destination - carDistance) * 0.06)))
                if lastCameraReport?.isCarVisible != false {
                    lastFocusedDistance = destination
                    cameraTravel = RouteMapTravel(from: Double(scrollView.contentOffset.y), to: Double(cameraOffset(for: destination)), duration: 0.85)
                }
            } else { carDistance = destination; carTravel = nil }
        }
        let assetsReady = projection != nil && city.image != nil
        placeholder.isHidden = assetsReady
        content.isHidden = !assetsReady
        nightTint.alpha = next.isDark ? 0.28 : 0
        backgroundColor = next.isDark ? UIColor(red: 0.11, green: 0.16, blue: 0.19, alpha: 1) : UIColor(red: 0.92, green: 0.92, blue: 0.86, alpha: 1)
        scrollView.isScrollEnabled = next.isActive && assetsReady
        updateCheckpointStyles()
        updateCheckpointPositions()
        updateLandmarkPositions()
        updateCarAndProgress()
        if self.recenterToken != recenterToken {
            self.recenterToken = recenterToken
            focusCamera(on: carTravel?.to ?? carDistance, animated: !next.reduceMotion)
        }
        if let stage = next.focusStageIndex, stage >= 0, stage < next.stageCount,
           old?.focusToken != next.focusToken || old?.focusStageIndex != stage {
            focusCamera(on: stagePosition(stage), animated: !next.reduceMotion && !rebuilding)
        }
        if next.reduceMotion || !next.isActive { stopAnimations(finish: true) }
        else { resumeAnimationsIfNeeded() }
        reportCameraPosition()
        #if DEBUG && targetEnvironment(simulator)
        // SwiftUI may activate the wrapped map after its last geometry change.
        // Retry the explicit QA request when that happens, not only during layout.
        scheduleScrollBoundaryProbeIfRequested()
        #endif
    }

    func tearDown() {
        disposed = true
        stopAnimations(finish: false)
        scrollView.delegate = nil
        NotificationCenter.default.removeObserver(self)
        onLandmark = { _ in }
        onCheckpoint = { _ in }
        onCameraPosition = { _ in }
    }

    private var currentIndex: Int { min(max(0, configuration?.currentStageIndex ?? 0), max(0, (configuration?.stageCount ?? 1) - 1)) }
    private func stagePosition(_ index: Int) -> Double { 12 + Double(index) * 18 }
    private func progressPosition(_ value: LearningRouteSceneConfiguration) -> Double {
        if value.stageCount > 0, value.completedStageIndices.count == value.stageCount { return stagePosition(value.stageCount - 1) + 6 }
        return stagePosition(min(max(0, value.currentStageIndex), max(0, value.stageCount - 1))) - 3.4
    }
    private var leftHandTraffic: Bool { configuration?.countryCode == "GB" }

    private func point(at distance: Double, lane: Bool = false) -> CGPoint? {
        guard let sample = projection?.sample(at: distance), contentDimensions.width > 0 else { return nil }
        let x = lane ? (leftHandTraffic ? sample.laneLeftX : sample.laneRightX) : sample.x
        let y = lane ? (leftHandTraffic ? sample.laneLeftY : sample.laneRightY) : sample.y
        return CGPoint(x: CGFloat(x) * renderedDimensions.width, y: CGFloat(y) * renderedDimensions.height - cityCropTop)
    }

    private func clampedOffset(_ value: CGFloat) -> CGFloat { max(0, min(max(0, contentDimensions.height - bounds.height), value)) }
    private func cameraOffset(for distance: Double) -> CGFloat {
        guard let point = point(at: distance, lane: true) else { return 0 }
        let freeHeight = max(80, bounds.height - CGFloat(configuration?.bottomOverlayInset ?? 160))
        // Show the current stop and its completed approach together with upcoming city blocks.
        let followsCurrent = configuration.map { abs(distance - progressPosition($0)) < 6 } ?? true
        let focusY = 44 + max(0, freeHeight - 44) * (followsCurrent ? 0.60 : 0.80)
        return clampedOffset(point.y - focusY)
    }
    private func setCameraOffset(_ value: CGFloat) {
        cameraWasUserDriven = false
        isSettingCameraOffset = true
        scrollView.setContentOffset(CGPoint(x: 0, y: clampedOffset(value)), animated: false)
        isSettingCameraOffset = false
    }
    private func focusCamera(on distance: Double, animated: Bool) {
        lastFocusedDistance = distance
        guard contentDimensions.width > 0, bounds.height > 1, bounds.size == viewportDimensions else {
            pendingFocusDistance = distance
            setNeedsLayout()
            return
        }
        let destination = cameraOffset(for: distance)
        if animated, abs(destination - scrollView.contentOffset.y) > 1 {
            cameraTravel = RouteMapTravel(from: Double(scrollView.contentOffset.y), to: Double(destination), duration: 0.40)
            resumeAnimationsIfNeeded()
        } else { cameraTravel = nil; setCameraOffset(destination) }
    }

    private func createCheckpointButtons() {
        guard let configuration else { return }
        for index in 0..<max(0, configuration.stageCount) {
            let button = RouteCheckpointButton()
            button.tag = index
            button.addTarget(self, action: #selector(openCheckpoint(_:)), for: .touchUpInside)
            content.addSubview(button)
            checkpoints[index] = button
            let caption = UILabel()
            caption.font = .systemFont(ofSize: 12, weight: .semibold)
            caption.numberOfLines = 3
            caption.lineBreakMode = .byWordWrapping
            caption.layer.cornerRadius = 9
            caption.clipsToBounds = true
            caption.layer.shadowColor = UIColor.black.cgColor
            caption.layer.shadowOpacity = 0.13
            caption.layer.shadowRadius = 3
            caption.layer.shadowOffset = CGSize(width: 0, height: 2)
            caption.isAccessibilityElement = false
            content.addSubview(caption)
            captions[index] = caption
        }
    }

    private func updateCheckpointStyles() {
        guard let configuration else { return }
        let traits = UITraitCollection(userInterfaceStyle: configuration.isDark ? .dark : .light)
        let success = UIColor(RoadTheme.success).resolvedColor(with: traits)
        let warning = UIColor(RoadTheme.warning).resolvedColor(with: traits)
        let blue = UIColor(red: 0.035, green: 0.36, blue: 1, alpha: 1)
        let ink = UIColor(red: 0.063, green: 0.114, blue: 0.275, alpha: 1)
        let paper = configuration.isDark ? UIColor(red: 0.19, green: 0.25, blue: 0.29, alpha: 1) : UIColor(white: 0.99, alpha: 0.98)
        for (index, button) in checkpoints {
            let completed = configuration.completedStageIndices.contains(index)
            let due = configuration.dueStageIndices.contains(index)
            let current = index == currentIndex
            let numericCurrent = current && !completed && !due
            button.circle.backgroundColor = completed && !due ? success : paper
            button.circle.layer.borderColor = (due ? warning : completed ? UIColor.white : numericCurrent ? blue : UIColor(red: 0.61, green: 0.65, blue: 0.69, alpha: 1)).cgColor
            button.circle.layer.borderWidth = numericCurrent ? 3.5 : 2.5
            button.circleDiameter = numericCurrent ? 44 : 38
            button.number.text = String(format: "%02d", index + 1)
            let numberBlue = configuration.isDark ? UIColor(red: 0.55, green: 0.75, blue: 1, alpha: 1) : blue
            button.number.textColor = numericCurrent ? numberBlue : configuration.isDark ? .white : ink
            button.number.isHidden = completed || due
            button.symbol.isHidden = !completed && !due
            button.symbol.image = UIImage(systemName: due ? "arrow.clockwise" : "checkmark", withConfiguration: UIImage.SymbolConfiguration(pointSize: 18, weight: .bold))
            button.symbol.tintColor = due ? warning : configuration.isDark ? ink : .white
            button.setNeedsLayout()
            let rawTitle = configuration.stageAccessibilityLabels.indices.contains(index) ? configuration.stageAccessibilityLabels[index] : String(format: rwText("Этап %d"), index + 1)
            let status = due ? rwText("Пора повторить") : completed ? rwText("Пройдено") : current ? rwText("Текущий этап") : rwText("Впереди")
            button.accessibilityLabel = "\(rawTitle). \(status)"
            button.accessibilityHint = rwText("Открыть этап")
            button.accessibilityTraits = current ? [.button, .selected] : [.button]
            if let caption = captions[index] {
                let title: String
                if configuration.stageMapLabels.indices.contains(index) { title = configuration.stageMapLabels[index] }
                else if let prefix = rawTitle.range(of: ". ") { title = String(rawTitle[prefix.upperBound...]) }
                else { title = rawTitle }
                caption.text = (completed || due ? String(format: "%02d ", index + 1) : "") + title
                caption.textColor = configuration.isDark ? .white : ink
                caption.backgroundColor = paper
                caption.isHidden = numericCurrent
            }
        }
    }

    private func updateCheckpointPositions() {
        guard contentDimensions.width > 0 else { return }
        for (index, button) in checkpoints {
            guard let point = point(at: stagePosition(index)) else { button.isHidden = true; captions[index]?.isHidden = true; continue }
            button.isHidden = false
            button.frame = CGRect(x: point.x - 24, y: point.y - 24, width: 48, height: 48)
            if let caption = captions[index] {
                let longestWord = (caption.text ?? "").split(separator: " ").map { (String($0) as NSString).size(withAttributes: [.font: caption.font!]).width }.max() ?? 0
                let textWidth = min(170, max(96, ceil(longestWord)))
                let ideal = caption.sizeThatFits(CGSize(width: textWidth, height: 90))
                let width = min(184, max(58, ideal.width + 14))
                let height = max(32, ideal.height + 10)
                let right = point.x + 26
                let x = right + width <= contentDimensions.width - 10 ? right : max(10, point.x - 26 - width)
                caption.frame = CGRect(x: x, y: point.y - height / 2, width: width, height: height)
                caption.textAlignment = .center
            }
        }
    }

    private func createLandmarkButtons() {
        landmarkButtons.values.forEach { $0.removeFromSuperview() }
        landmarkButtons.removeAll()
        for anchor in projection?.landmarks ?? [] {
            guard RouteLandmark.find(anchor.id) != nil,
                  anchor.x.isFinite, anchor.y.isFinite,
                  (0...1).contains(anchor.x), (0...1).contains(anchor.y) else { continue }
            let button = UIButton(type: .system)
            button.accessibilityIdentifier = "route-landmark-" + anchor.id
            button.addAction(UIAction { [weak self] _ in
                guard let self, self.configuration?.isActive == true,
                      !self.scrollView.isDragging, !self.scrollView.isDecelerating else { return }
                self.onLandmark(anchor.id)
            }, for: .touchUpInside)
            button.layer.shadowColor = UIColor.black.cgColor
            button.layer.shadowOpacity = 0.18
            button.layer.shadowRadius = 6
            button.layer.shadowOffset = CGSize(width: 0, height: 3)
            landmarkButtons[anchor.id] = button
            content.addSubview(button)
        }
    }

    private func updateLandmarkPositions() {
        guard renderedDimensions.width > 0 else { return }
        let copy = LandmarkCopy.current
        var occupiedLandmarks: [CGRect] = []
        for anchor in projection?.landmarks ?? [] {
            guard let button = landmarkButtons[anchor.id] else { continue }
            var style = UIButton.Configuration.filled()
            style.title = copy.explore
            style.image = UIImage(systemName: "building.columns.fill")
            style.preferredSymbolConfigurationForImage = UIImage.SymbolConfiguration(pointSize: 15, weight: .semibold)
            style.imagePadding = 7
            style.baseForegroundColor = configuration?.isDark == true ? .white : .systemBlue
            style.baseBackgroundColor = configuration?.isDark == true ? UIColor(red: 0.13, green: 0.20, blue: 0.26, alpha: 1) : .white
            style.cornerStyle = .capsule
            style.contentInsets = NSDirectionalEdgeInsets(top: 10, leading: 13, bottom: 10, trailing: 13)
            style.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { incoming in
                var result = incoming
                result.font = UIFontMetrics(forTextStyle: .caption1).scaledFont(for: .systemFont(ofSize: 13, weight: .semibold), maximumPointSize: 18)
                return result
            }
            button.configuration = style
            button.accessibilityLabel = RouteLandmark.find(anchor.id)?.copy.title ?? copy.explore
            button.accessibilityHint = copy.explore + ". " + copy.photos
            button.isEnabled = configuration?.isActive == true
            let size = button.sizeThatFits(CGSize(width: 180, height: CGFloat.greatestFiniteMagnitude))
            let height = max(44, size.height)
            let width = min(180, max(108, size.width))
            let x = min(renderedDimensions.width - width - 10, max(10, CGFloat(anchor.x) * renderedDimensions.width - width / 2))
            let y = CGFloat(anchor.y) * renderedDimensions.height - cityCropTop - height / 2
            let obstacles = checkpoints.values.map { $0.frame.insetBy(dx: -8, dy: -8) }
                + captions.values.filter { !$0.isHidden }.map { $0.frame.insetBy(dx: -8, dy: -8) }
                + occupiedLandmarks
            let candidates = [CGFloat(0), 52, -52, 104, -104].map {
                CGRect(x: x, y: max(4, min(contentDimensions.height - height - 4, y + $0)), width: width, height: height)
            }
            if let frame = candidates.first(where: { candidate in !obstacles.contains(where: { $0.intersects(candidate) }) }) {
                button.frame = frame
                occupiedLandmarks.append(frame.insetBy(dx: -8, dy: -8))
                button.isHidden = false
            } else { button.isHidden = true }
        }
    }

    private func updateCarAndProgress() {
        guard let point = point(at: carDistance, lane: true) else { car.isHidden = true; return }
        car.isHidden = false
        car.bounds = CGRect(x: 0, y: 0, width: 35, height: 35)
        car.center = point
        if let before = self.point(at: carDistance - 0.5, lane: true), let after = self.point(at: carDistance + 0.5, lane: true) {
            let angle = atan2(Double(after.x - before.x), -Double(after.y - before.y))
            let wrapped = (angle + 2 * Double.pi).truncatingRemainder(dividingBy: 2 * Double.pi)
            let index = Int((wrapped / (2 * Double.pi) * 32).rounded()) % 32
            if index != lastSpriteIndex {
                car.image = RouteCityAssets.car(index: index)
                lastSpriteIndex = index
            }
            let spriteHeading = Double(index) / 32 * 2 * Double.pi
            let residual = atan2(sin(angle - spriteHeading), cos(angle - spriteHeading))
            car.transform = CGAffineTransform(rotationAngle: CGFloat(residual))
        }
        let path = UIBezierPath()
        let start = stagePosition(0) - 3.4
        if carDistance > start + 0.05, let startPoint = self.point(at: start, lane: false), let projection {
            path.move(to: startPoint)
            for sample in projection.samples where sample.distance > start && sample.distance < carDistance {
                if let p = self.point(at: sample.distance, lane: false) { path.addLine(to: p) }
            }
            if let centre = self.point(at: carDistance, lane: false) { path.addLine(to: centre) }
        }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        progressGlow.path = path.cgPath
        progressLine.path = path.cgPath
        progressMarkings.path = path.cgPath
        let pathBounds = path.bounds.insetBy(dx: -30, dy: -20)
        progressFade.frame = pathBounds
        let fade = min(0.24, 26 / max(1, pathBounds.height))
        progressFade.locations = [0, NSNumber(value: Double(fade)), NSNumber(value: Double(1 - fade)), 1]
        let width = max(20, min(40, contentDimensions.width * 0.084))
        progressLine.lineWidth = width
        progressGlow.lineWidth = width * 1.24
        CATransaction.commit()
        reportCameraPosition()
    }

    @objc private func openCheckpoint(_ button: UIButton) {
        guard configuration?.isActive == true, !scrollView.isDragging, !scrollView.isDecelerating else { return }
        onCheckpoint(button.tag)
    }

    func scrollViewWillBeginDragging(_ scrollView: UIScrollView) {
        cameraTravel = nil
        if carTravel == nil { stopAnimations(finish: false) }
    }
    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        reportCameraPosition(userDriven: !isSettingCameraOffset && (scrollView.isDragging || scrollView.isTracking || scrollView.isDecelerating))
    }

    override func accessibilityScroll(_ direction: UIAccessibilityScrollDirection) -> Bool {
        guard configuration?.isActive == true else { return false }
        let delta: CGFloat
        switch direction {
        case .up, .next: delta = bounds.height * 0.70
        case .down, .previous: delta = -bounds.height * 0.70
        default: return false
        }
        let destination = clampedOffset(scrollView.contentOffset.y + delta)
        let pixel = 1 / max(1, window?.screen.scale ?? traitCollection.displayScale)
        guard abs(destination - scrollView.contentOffset.y) >= pixel * 0.5 else { return false }
        cameraTravel = nil
        setCameraOffset(destination)
        UIAccessibility.post(notification: .pageScrolled, argument: nil)
        return true
    }

    #if DEBUG && targetEnvironment(simulator)
    /// Explicit QA instrumentation on the ordinary app view. It changes only the camera,
    /// exercising the same accessibility scroll entry point and reading live UIKit geometry.
    /// No fixture, progress injection, screenshot-only view or production behavior is added.
    private func scheduleScrollBoundaryProbeIfRequested() {
        let arguments = ProcessInfo.processInfo.arguments
        let minimum = arguments.contains("-route-scroll-probe-min")
        let maximum = arguments.contains("-route-scroll-probe-max")
        guard (minimum || maximum), !didScheduleScrollProbe, window != nil,
              configuration?.isActive == true, contentDimensions.height > bounds.height else { return }
        didScheduleScrollProbe = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in
            guard let self else { return }
            guard self.window != nil, self.configuration?.isActive == true else {
                self.didScheduleScrollProbe = false
                return
            }
            self.stopAnimations(finish: true)
            let direction: UIAccessibilityScrollDirection = minimum ? .down : .up
            let initialOffset = self.scrollView.contentOffset.y
            var successfulScrolls = 0
            while successfulScrolls < 100, self.accessibilityScroll(direction) { successfulScrolls += 1 }
            let reachedOffset = self.scrollView.contentOffset.y
            var beyondAttempts: [[String: Any]] = []
            for _ in 0..<5 {
                let accepted = self.accessibilityScroll(direction)
                beyondAttempts.append(["accepted": accepted, "offsetY": Double(self.scrollView.contentOffset.y)])
            }
            self.reportCameraPosition(userDriven: true)
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in
                guard let self, let window = self.window else { return }
                let maximumOffset = max(0, self.scrollView.contentSize.height - self.scrollView.bounds.height)
                let name = minimum ? "minimum" : "maximum"
                let expected = minimum ? CGFloat.zero : maximumOffset
                let result: [String: Any] = [
                    "kind": "Running native UIKit view; accessibilityScroll instrumentation",
                    "edge": name, "initialOffsetY": Double(initialOffset),
                    "successfulScrolls": successfulScrolls, "reachedOffsetY": Double(reachedOffset),
                    "finalOffsetY": Double(self.scrollView.contentOffset.y),
                    "expectedOffsetY": Double(expected), "maximumOffsetY": Double(maximumOffset),
                    "contentHeight": Double(self.scrollView.contentSize.height),
                    "viewportHeight": Double(self.scrollView.bounds.height),
                    "cropTop": Double(self.cityCropTop), "bounces": self.scrollView.bounces,
                    "beyondAttempts": beyondAttempts,
                    "atExactLimit": abs(self.scrollView.contentOffset.y - expected) < 0.01,
                    "currentStageIndex": self.configuration?.currentStageIndex ?? -1,
                    "completedStages": (self.configuration?.completedStageIndices ?? []).sorted()
                ]
                let folder = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
                    .appendingPathComponent("route-boundary-probe", isDirectory: true)
                do {
                    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                    try JSONSerialization.data(withJSONObject: result, options: [.prettyPrinted, .sortedKeys])
                        .write(to: folder.appendingPathComponent(name + ".json"), options: .atomic)
                    let format = UIGraphicsImageRendererFormat(); format.scale = window.screen.scale
                    let image = UIGraphicsImageRenderer(bounds: window.bounds, format: format).image { _ in
                        window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
                    }
                    try image.pngData()?.write(to: folder.appendingPathComponent(name + ".png"), options: .atomic)
                    print("ROUTE_BOUNDARY_PROBE", name, result["atExactLimit"] ?? false)
                } catch { print("ROUTE_BOUNDARY_PROBE_ERROR", error.localizedDescription) }
            }
        }
    }
    #endif

    private func reportCameraPosition(userDriven: Bool? = nil) {
        guard contentDimensions.height > 0, bounds.height > 0 else { return }
        if let userDriven { cameraWasUserDriven = userDriven }
        let visibleTop: CGFloat = 44
        let visibleBottom = bounds.height - CGFloat(configuration?.bottomOverlayInset ?? 160) - 8
        let screenCar = CGPoint(x: car.center.x, y: car.center.y - scrollView.contentOffset.y)
        let visible = !car.isHidden && car.image != nil && screenCar.y > visibleTop + 20 && screenCar.y < visibleBottom - 20 && screenCar.x > 16 && screenCar.x < bounds.width - 16
        let fraction = Double(scrollView.contentOffset.y / max(1, contentDimensions.height - bounds.height))
        let value = LearningRouteCameraPosition(cameraProgress: max(0, min(1, 1 - fraction)), isCarVisible: visible, isUserDriven: cameraWasUserDriven)
        var accessible: [UIView] = []
        for index in checkpoints.keys.sorted() {
            guard let button = checkpoints[index] else { continue }
            let rect = button.frame.offsetBy(dx: 0, dy: -scrollView.contentOffset.y)
            if rect.minY > visibleTop, rect.maxY < visibleBottom { accessible.append(button) }
        }
        for button in landmarkButtons.values where !button.isHidden {
            let rect = button.frame.offsetBy(dx: 0, dy: -scrollView.contentOffset.y)
            if rect.minY > visibleTop, rect.maxY < visibleBottom { accessible.append(button) }
        }
        scrollView.accessibilityElements = accessible
        if let old = lastCameraReport, old.isCarVisible == value.isCarVisible, old.isUserDriven == value.isUserDriven, abs(old.cameraProgress - value.cameraProgress) < 0.005 { return }
        lastCameraReport = value
        DispatchQueue.main.async { [weak self] in
            guard let self, !self.disposed, self.window != nil, self.configuration?.isActive == true, self.lastCameraReport == value else { return }
            self.onCameraPosition(value)
        }
    }

    private func resumeAnimationsIfNeeded() {
        guard displayLink == nil, window != nil, configuration?.isActive == true, applicationIsActive, !disposed,
              carTravel != nil || cameraTravel != nil else { return }
        lastTimestamp = 0
        let link = CADisplayLink(target: self, selector: #selector(animate(_:)))
        link.preferredFrameRateRange = CAFrameRateRange(minimum: 30, maximum: 60, preferred: 60)
        link.add(to: .main, forMode: .common)
        displayLink = link
    }

    @objc private func animate(_ link: CADisplayLink) {
        guard configuration?.isActive == true, window != nil, applicationIsActive else { stopAnimations(finish: true); return }
        let dt = lastTimestamp == 0 ? 0 : min(0.10, link.timestamp - lastTimestamp)
        lastTimestamp = link.timestamp
        if var travel = carTravel {
            travel.elapsed += dt
            carDistance = travel.position
            carTravel = travel.finished ? nil : travel
            updateCarAndProgress()
        }
        if var travel = cameraTravel {
            travel.elapsed += dt
            cameraTravel = travel.finished ? nil : travel
            setCameraOffset(CGFloat(travel.position))
        }
        if carTravel == nil && cameraTravel == nil { stopAnimations(finish: false) }
    }

    private func stopAnimations(finish: Bool) {
        displayLink?.invalidate()
        displayLink = nil
        lastTimestamp = 0
        if finish {
            if let travel = carTravel { carDistance = travel.to }
            if let travel = cameraTravel { setCameraOffset(CGFloat(travel.to)) }
            updateCarAndProgress()
        }
        carTravel = nil
        cameraTravel = nil
    }
    @objc private func applicationBecameInactive() { applicationIsActive = false; stopAnimations(finish: true) }
    @objc private func applicationBecameActive() { applicationIsActive = true; resumeAnimationsIfNeeded(); reportCameraPosition() }
}

@MainActor private final class RouteCheckpointButton: UIButton {
    let circle = UIView()
    let number = UILabel()
    let symbol = UIImageView()
    var circleDiameter: CGFloat = 38
    init() {
        super.init(frame: .zero)
        circle.isUserInteractionEnabled = false
        circle.layer.shadowColor = UIColor.black.cgColor
        circle.layer.shadowOpacity = 0.22
        circle.layer.shadowRadius = 4
        circle.layer.shadowOffset = CGSize(width: 0, height: 2)
        addSubview(circle)
        number.textAlignment = .center
        number.font = .systemFont(ofSize: 16, weight: .bold)
        circle.addSubview(number)
        symbol.contentMode = .scaleAspectFit
        circle.addSubview(symbol)
        isAccessibilityElement = true
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
    override func layoutSubviews() {
        super.layoutSubviews()
        circle.frame = CGRect(x: (bounds.width - circleDiameter) / 2, y: (bounds.height - circleDiameter) / 2, width: circleDiameter, height: circleDiameter)
        circle.layer.cornerRadius = circleDiameter / 2
        number.frame = circle.bounds
        symbol.frame = circle.bounds.insetBy(dx: 9, dy: 9)
    }
    override var isHighlighted: Bool {
        didSet { circle.alpha = isHighlighted ? 0.72 : 1 }
    }
}

private struct RouteMapTravel {
    let from: Double
    let to: Double
    let duration: Double
    var elapsed: Double = 0
    var finished: Bool { elapsed >= duration }
    var position: Double { let t = min(1, elapsed / duration); return from + (to - from) * t * t * (3 - 2 * t) }
}

private struct RouteCityProjection: Decodable {
    let version: Int
    let imageWidth: Int
    let imageHeight: Int
    let routeLength: Double
    let routeStart: Double
    let routeEnd: Double
    let samples: [RouteCitySample]
    let landmarks: [RouteLandmarkAnchor]?

    func sample(at distance: Double) -> RouteCitySample? {
        guard let first = samples.first, let last = samples.last else { return nil }
        if distance <= first.distance { return first }
        if distance >= last.distance { return last }
        var low = 0, high = samples.count - 1
        while high - low > 1 {
            let middle = (low + high) / 2
            if samples[middle].distance <= distance { low = middle } else { high = middle }
        }
        let a = samples[low], b = samples[high]
        let t = (distance - a.distance) / max(0.0001, b.distance - a.distance)
        return .init(distance: distance, x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t,
                     laneRightX: a.laneRightX + (b.laneRightX - a.laneRightX) * t, laneRightY: a.laneRightY + (b.laneRightY - a.laneRightY) * t,
                     laneLeftX: a.laneLeftX + (b.laneLeftX - a.laneLeftX) * t, laneLeftY: a.laneLeftY + (b.laneLeftY - a.laneLeftY) * t,
                     heading: a.heading + (b.heading - a.heading) * t)
    }
}

private struct RouteLandmarkAnchor: Decodable {
    let id: String
    let x, y: Double
}

private struct RouteCitySample: Decodable {
    let distance: Double
    let x, y: Double
    let laneRightX, laneRightY: Double
    let laneLeftX, laneLeftY: Double
    let heading: Double
}

@MainActor private enum RouteCityAssets {
    static let cities = NSCache<NSString, UIImage>()
    static var projections: [String: RouteCityProjection] = [:]
    static var cars: [Int: UIImage] = [:]
    static func city(country: String) -> UIImage? {
        let name = "route-city-\(country.lowercased())"
        if let cached = cities.object(forKey: name as NSString) { return cached }
        guard let url = Bundle.main.url(forResource: name, withExtension: "png"), let image = UIImage(contentsOfFile: url.path) else { return nil }
        cities.totalCostLimit = 96 * 1024 * 1024
        cities.countLimit = 3
        let cost = (image.cgImage?.bytesPerRow ?? 0) * (image.cgImage?.height ?? 0)
        cities.setObject(image, forKey: name as NSString, cost: cost)
        return image
    }
    static func projection(country: String) -> RouteCityProjection? {
        let name = "route-city-\(country.lowercased())"
        if let cached = projections[name] { return cached }
        guard let url = Bundle.main.url(forResource: name, withExtension: "json"), let data = try? Data(contentsOf: url),
              let projection = try? JSONDecoder().decode(RouteCityProjection.self, from: data), projection.version == 2,
              projection.imageWidth > 0, projection.imageHeight > 0, projection.samples.count > 1,
              zip(projection.samples, projection.samples.dropFirst()).allSatisfy({ $0.distance < $1.distance }),
              projection.samples.allSatisfy({ $0.distance.isFinite && $0.x.isFinite && $0.y.isFinite && $0.laneRightX.isFinite && $0.laneRightY.isFinite && $0.laneLeftX.isFinite && $0.laneLeftY.isFinite }) else { return nil }
        projections[name] = projection
        return projection
    }
    static func car(index: Int) -> UIImage? {
        if let cached = cars[index] { return cached }
        let name = String(format: "route-car-%02d", index)
        guard let url = Bundle.main.url(forResource: name, withExtension: "png"), let image = UIImage(contentsOfFile: url.path) else { return nil }
        cars[index] = image
        return image
    }
}
