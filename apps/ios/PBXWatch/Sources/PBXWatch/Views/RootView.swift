import SwiftUI

struct RootView: View {
    @EnvironmentObject var api: APIClient

    var body: some View {
        Group {
            if api.token == nil {
                AuthView()
            } else {
                DashboardView()
            }
        }
    }
}
