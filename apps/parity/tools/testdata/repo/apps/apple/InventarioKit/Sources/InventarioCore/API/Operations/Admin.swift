extension Operations {
    enum Tenants {
        static let list = APIOperation(.get, "/admin/tenants")
    }
}
