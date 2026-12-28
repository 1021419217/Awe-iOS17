// SPDX-License-Identifier: GPL-3.0-only
import AweCore
import CoreLocation

/// 现在在哪个城市。只要城市名，坐标不存也不发出去；上次的城市记在本机，打开就有
@MainActor
@Observable
final class Locator {
    static let shared = Locator()
    enum State { case idle, locating, denied, failed }
    private enum Failure: Error { case denied, failed }

    private(set) var city: City?
    private(set) var state: State = .idle
    /// 自己挑过城市就不再跟着定位变
    @ObservationIgnored private var isChosen: Bool
    @ObservationIgnored private var hasLocated = false
    @ObservationIgnored private var manager: CLLocationManager?
    @ObservationIgnored private var locationDelegate: LocationDelegate?
    private static let key = "nearby.city", chosenKey = "nearby.chosen"

    private init() {
        let d = UserDefaults.standard
        city = d.data(forKey: Self.key).flatMap { try? JSONDecoder().decode(City.self, from: $0) }
        isChosen = d.bool(forKey: Self.chosenKey)
    }

    func choose(_ c: City) { isChosen = true; set(c) }

    /// 第一次打开同城时定位，之后每次启动对一次
    func locateIfNeeded() async { if !isChosen, !hasLocated { await locate() } }

    func locate() async {
        guard state != .locating else { return }
        state = .locating
        let m = CLLocationManager()
        let d = LocationDelegate()
        manager = m
        locationDelegate = d
        defer { manager = nil; locationDelegate = nil; m.delegate = nil }

        let result = await withCheckedContinuation { (cont: CheckedContinuation<Result<CLLocation, Failure>, Never>) in
            let once = Once(cont)
            d.onLocation = { loc in once.finish(loc.map { .success($0) } ?? .failure(.failed)) }
            d.onDenied = { once.finish(.failure(.denied)) }
            m.delegate = d
            switch m.authorizationStatus {
            case .denied, .restricted:
                d.onDenied?()
            case .authorizedWhenInUse, .authorizedAlways:
                m.requestLocation()
            default:
                m.requestWhenInUseAuthorization()
            }
        }
        switch result {
        case .failure(.denied): state = .denied; return
        case .failure(.failed): state = .failed; return
        case .success(let l):
            guard let found = await Self.city(at: l) else { state = .failed; return }
            hasLocated = true
            isChosen = false
            state = .idle
            set(found)
        }
    }

    private func set(_ c: City) {
        city = c
        state = .idle
        UserDefaults.standard.set(try? JSONEncoder().encode(c), forKey: Self.key)
        UserDefaults.standard.set(isChosen, forKey: Self.chosenKey)
    }

    private static func city(at l: CLLocation) async -> City? {
        let geocoder = CLGeocoder()
        let marks = try? await geocoder.reverseGeocodeLocation(l, preferredLocale: Locale(identifier: "zh_CN"))
        guard let p = marks?.first else { return nil }
        return (p.locality ?? p.subAdministrativeArea).flatMap(City.init(named:))
    }

    @MainActor
    private final class Once {
        private var done = false
        private let cont: CheckedContinuation<Result<CLLocation, Failure>, Never>
        init(_ cont: CheckedContinuation<Result<CLLocation, Failure>, Never>) { self.cont = cont }
        func finish(_ r: Result<CLLocation, Failure>) {
            guard !done else { return }
            done = true
            cont.resume(returning: r)
        }
    }

    private final class LocationDelegate: NSObject, CLLocationManagerDelegate {
        var onLocation: ((CLLocation?) -> Void)?
        var onDenied: (() -> Void)?

        func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
            Task { @MainActor [weak self] in
                guard let self else { return }
                switch manager.authorizationStatus {
                case .denied, .restricted: self.onDenied?()
                case .authorizedWhenInUse, .authorizedAlways: manager.requestLocation()
                default: break
                }
            }
        }

        func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
            let loc = locations.last
            Task { @MainActor [weak self] in self?.onLocation?(loc) }
        }

        func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
            Task { @MainActor [weak self] in self?.onLocation?(nil) }
        }
    }
}
