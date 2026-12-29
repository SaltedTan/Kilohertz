import Combine
import ServiceManagement

@MainActor
protocol LoginItemService {
    var status: SMAppService.Status { get }
    func register() throws
    func unregister() throws
}

extension SMAppService: LoginItemService {}

// macOS owns the registration, including changes made in System Settings.
@MainActor
final class LoginItem: ObservableObject {
    private let service: any LoginItemService
    @Published private(set) var status: SMAppService.Status
    @Published private(set) var errorMessage: String?

    init(service: any LoginItemService) {
        self.service = service
        status = service.status
    }

    var isEnabled: Bool { status == .enabled }

    // A main app with no prior registration can report .notFound, even
    // when launched from Applications. Allow the first registration.
    var canChange: Bool {
        status == .enabled || status == .notRegistered || status == .notFound
    }

    func refresh() {
        let current = service.status
        if status != current {
            status = current
            errorMessage = nil
        }
    }

    func setEnabled(_ enabled: Bool) {
        refresh()
        guard canChange, enabled != isEnabled else { return }
        errorMessage = nil
        do {
            if enabled {
                try service.register()
            } else {
                try service.unregister()
            }
        } catch {
            errorMessage = enabled
                ? "Couldn’t add Kilohertz to Login Items. Try opening it from Applications."
                : "Couldn’t remove Kilohertz. Check Login Items in System Settings."
        }
        refresh()
    }
}
