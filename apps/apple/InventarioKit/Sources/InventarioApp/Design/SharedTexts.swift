import Foundation

/// The common texts that the administration shows, too. The symbols of a String Catalog stay inside their module.
extension LocalizedStringResource {
    public enum Shared {
        public static var aboutAndLicenses: LocalizedStringResource { .About.aboutAndLicenses }
        public static var cancel: LocalizedStringResource { .Common.cancel }
        public static var email: LocalizedStringResource { .Common.email }
        public static var role: LocalizedStringResource { .Common.role }
        public static var signOut: LocalizedStringResource { .Common.signOut }
        public static var twoStep: LocalizedStringResource { .Common.twoStep }
    }
}
