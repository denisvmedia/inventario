import UIKit

extension UIKeyboardType {
    /// The keyboard for an amount. On an iPad the decimal pad floats above the form. It stays in its place when the
    /// form scrolls, and covers the field.
    static var amount: UIKeyboardType { ofNumbers(.decimalPad) }
    static var count: UIKeyboardType { ofNumbers(.numberPad) }
    /// A number below zero needs a minus, which the pads do not have.
    static var signedNumber: UIKeyboardType { .numbersAndPunctuation }

    private static func ofNumbers(_ pad: UIKeyboardType) -> UIKeyboardType {
        UIDevice.current.userInterfaceIdiom == .pad ? .numbersAndPunctuation : pad
    }
}
