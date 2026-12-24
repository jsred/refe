import Combine
import ServiceManagement

protocol LoginService {
    var status: SMAppService.Status { get }
    func register() throws
    func unregister() throws
}

extension SMAppService: LoginService {}

@MainActor
public final class LoginItem: ObservableObject {
    @Published public private(set) var isEnabled: Bool
    private let service: LoginService
    private let openSettings: () -> Void

    public convenience init() {
        self.init(service: SMAppService.mainApp, openSettings: SMAppService.openSystemSettingsLoginItems)
    }

    init(service: LoginService, openSettings: @escaping () -> Void) {
        self.service = service
        self.openSettings = openSettings
        isEnabled = service.status == .enabled
    }

    public func refresh() {
        isEnabled = service.status == .enabled
    }

    public func setEnabled(_ enabled: Bool) throws {
        defer { refresh() }
        let status = service.status
        if enabled {
            guard status != .enabled else { return }
            // A revoked login item is still registered. Only the user can approve it.
            if status != .requiresApproval {
                try service.register()
            }
            if service.status == .requiresApproval {
                openSettings()
            }
        } else if status == .enabled || status == .requiresApproval {
            try service.unregister()
        }
    }
}
