//
//  Extensions.swift
//  iina
//
//  Created by lhc on 12/8/16.
//  Copyright © 2016 lhc. All rights reserved.
//

import Cocoa
import CryptoKit
import MediaPlayer

extension Array {

  /// Form a string containing the contents of this array suitable for use in a log message.
  /// - Parameter indent: Number of spaces to indent each line.
  /// - Returns: Contents of this array formatted for inclusion in a log message.
  func toStringForLog(indent: Int = 2) -> String {
    guard !isEmpty else { return "" }
    let prefix = "\n" + String(repeating: " ", count: indent)
    let sorted = sorted(by: { "\($0)" < "\($1)" })
    return prefix + sorted.compactMap({ "\($0)" }).joined(separator: prefix)
  }
}

extension CGPoint {
  /**
   Uses the Pythagorean theorem to calculate the distance between two points.

   This method calculates the straight-line distance (Euclidean distance) between the current point and another `CGPoint`. It is useful for measuring distances in a two-dimensional coordinate system, such as when working with points on a canvas or in a graphics context.

   - Parameter to: The target `CGPoint` to which the distance will be calculated.
   - Returns: A `CGFloat` representing the distance between the two points.

   Example usage:
   ```swift
   let pointA = CGPoint(x: 0, y: 0)
   let pointB = CGPoint(x: 3, y: 4)
   let distance = pointA.distance(to: pointB)
   print("Distance between pointA and pointB is \(distance)")  // Output: 5.0
   ```
   */
  func distance(to: CGPoint) -> CGFloat {
    return sqrt(pow(self.x - to.x, 2) + pow(self.y - to.y, 2))
  }
}

extension Dictionary where Key: StringProtocol {

  /// Form a string containing the contents of this dictionary suitable for use in a log message.
  /// - Parameter indent: Number of spaces to indent each line.
  /// - Returns: Contents of this dictionary formatted for inclusion in a log message.
  func toStringForLog(indent: Int = 2) -> String {
    guard !isEmpty else { return "" }
    var message = ""
    let prefix = "\n" + String(repeating: " ", count: indent)
    let sorted = self.sorted( by: { $0.0 < $1.0 })
    for (key, value) in sorted {
      message += prefix + key + ": "
      if let dict = value as? [String: Any] {
        message += dict.toStringForLog(indent: indent + 2)
        continue
      }
      if let array = value as? [Any] {
        message += array.toStringForLog(indent: indent + 2)
        continue
      }
      message += "\(value)"
    }
    return message
  }
}

extension NSSize {

  /**
   Returns the aspect ratio (width divided by height) of the size.

   This property asserts that neither width nor height is zero, and then calculates the aspect ratio.

   - Returns: The aspect ratio of the size as a `CGFloat`.
   */
  var aspect: CGFloat {
    get {
      assert(width != 0 && height != 0)
      return width / height
    }
  }

  /**
   Resizes the current size to be no smaller than a given minimum size while maintaining the same aspect ratio.

   This method checks if the current size is already larger than the given minimum size, and if not, it resizes the current size to the minimum size, preserving the aspect ratio.

   - Parameter minSize: The minimum size that the current size should satisfy.
   - Returns: The resized `NSSize` that satisfies the minimum size requirement while keeping the same aspect ratio.
   */
  func satisfyMinSizeWithSameAspectRatio(_ minSize: NSSize) -> NSSize {
    if width >= minSize.width && height >= minSize.height {
      return self
    } else {
      return grow(toSize: minSize)
    }
  }

  /**
   Resizes the current size to be no larger than a given maximum size while maintaining the same aspect ratio.

   This method checks if the current size is already smaller than the given maximum size, and if not, it resizes the current size to the maximum size, preserving the aspect ratio.

   - Parameter maxSize: The maximum size that the current size should satisfy.
   - Returns: The resized `NSSize` that satisfies the maximum size requirement while keeping the same aspect ratio.
   */
  func satisfyMaxSizeWithSameAspectRatio(_ maxSize: NSSize) -> NSSize {
    if width <= maxSize.width && height <= maxSize.height {
      return self
    } else {
      return shrink(toSize: maxSize)
    }
  }

  /**
   Crops the current size to fit within a target aspect ratio, reducing either the width or height to match the aspect ratio of the target rectangle.

   - Parameter aspectRect: A rectangle or size structure that contains the desired aspect ratio.
   - Returns: The cropped `NSSize` that fits within the given aspect ratio.
   */
  func crop(withAspect aspectRect: Aspect) -> NSSize {
    let targetAspect = aspectRect.value
    if aspect > targetAspect {
      return NSSize(width: height * targetAspect, height: height)
    } else {
      return NSSize(width: width, height: width / targetAspect)
    }
  }

  /**
   Given another size S, returns a size that:

   - maintains the same aspect ratio;
   - has same height or/and width as S;
   - always bigger than S.

   - parameter toSize: The given size S.

   ```
   +--+------+--+
   |  |      |  |
   |  |  S   |  |<-- The result size
   |  |      |  |
   +--+------+--+
   ```
   */
  func grow(toSize size: NSSize) -> NSSize {
    if width == 0 || height == 0 {
      return size
    }
    let sizeAspect = size.aspect
    if aspect > sizeAspect {  // self is wider, grow to meet height
      return NSSize(width: size.height * aspect, height: size.height)
    } else {
      return NSSize(width: size.width, height: size.width / aspect)
    }
  }

  /**
   Given another size S, returns a size that:

   - maintains the same aspect ratio;
   - has same height or/and width as S;
   - always smaller than S.

   - parameter toSize: The given size S.

   ```
   +--+------+--+
   |  |The   |  |
   |  |result|  |<-- S
   |  |size  |  |
   +--+------+--+
   ```
   */
  func shrink(toSize size: NSSize) -> NSSize {
    if width == 0 || height == 0 {
      return size
    }
    let sizeAspect = size.aspect
    if aspect < sizeAspect { // self is taller, shrink to meet height
      return NSSize(width: size.height * aspect, height: size.height)
    } else {
      return NSSize(width: size.width, height: size.width / aspect)
    }
  }
  /**
   Returns a `NSRect` that represents the size centered within the given `NSRect`.

   This method calculates a new rectangle (`NSRect`) where the current size (`NSSize`) is centered inside the provided rectangle (`rect`). It is useful when you need to center one view or size within another, maintaining its dimensions.

   - Parameter rect: The rectangle within which to center the current size.
   - Returns: A `NSRect` where the current size is centered inside the given rectangle.

   Example usage:
   ```swift
   let size = NSSize(width: 100, height: 50)
   let containerRect = NSRect(x: 0, y: 0, width: 300, height: 200)
   let centeredRect = size.centeredRect(in: containerRect)
   print(centeredRect)  // Output: NSRect(x: 100.0, y: 75.0, width: 100.0, height: 50.0)
   ```
   */
  func centeredRect(in rect: NSRect) -> NSRect {
    return NSRect(x: rect.origin.x + (rect.width - width) / 2,
                  y: rect.origin.y + (rect.height - height) / 2,
                  width: width,
                  height: height)
  }
  /**
   Multiplies both the width and height of the current size by a given multiplier.

   This method returns a new `NSSize` where both the width and height are scaled by the given multiplier. It is useful for proportionally resizing an object.

   - Parameter multiplier: The multiplier used to scale both width and height.
   - Returns: A new `NSSize` with the dimensions scaled by the multiplier.

   Example usage:
   ```swift
   let size = NSSize(width: 100, height: 50)
   let scaledSize = size.multiply(2.0)
   print(scaledSize)  // Output: NSSize(width: 200.0, height: 100.0)
   ```
   */
  func multiply(_ multiplier: CGFloat) -> NSSize {
    return NSSize(width: width * multiplier, height: height * multiplier)
  }
  /**
   Adds a given value to both the width and height of the current size.

   This method returns a new `NSSize` where the provided value is added to both the width and height. It is useful for increasing the size by a fixed amount.

   - Parameter value: The value to be added to both the width and height.
   - Returns: A new `NSSize` with the increased dimensions.

   Example usage:
   ```swift
   let size = NSSize(width: 100, height: 50)
   let newSize = size.add(10)
   print(newSize)  // Output: NSSize(width: 110.0, height: 60.0)
   ```
   */
  func add(_ value: CGFloat) -> NSSize {
    return NSSize(width: width + value, height: height + value)
  }

}


extension NSRect {

  init(vertexPoint pt1: NSPoint, and pt2: NSPoint) {
    self.init(x: min(pt1.x, pt2.x),
              y: min(pt1.y, pt2.y),
              width: abs(pt1.x - pt2.x),
              height: abs(pt1.y - pt2.y))
  }

  func centeredResize(to newSize: NSSize) -> NSRect {
    return NSRect(x: origin.x - (newSize.width - size.width) / 2,
                  y: origin.y - (newSize.height - size.height) / 2,
                  width: newSize.width,
                  height: newSize.height)
  }

  /// Return the rect size after resizing; extend/shrink the left edge if `fromLeft` is true.
  func horizontallyResized(by delta: CGFloat, fromLeft: Bool) -> NSRect {
    return NSRect(x: fromLeft ? origin.x - delta : origin.x,
                  y: origin.y,
                  width: size.width + delta,
                  height: size.height)
  }

  /// Resize to a target rect's aspect ratio but preserve the current area.
  func areaPreservingResized(newWidth width: CGFloat, height: CGFloat, minSize: NSSize) -> NSRect {
    let targetAspectRatio = width / height
    let currentArea = size.width * size.height

    let newWidth = sqrt(currentArea * targetAspectRatio)
    let size = NSSize(width: newWidth, height:  currentArea / newWidth)
      .satisfyMinSizeWithSameAspectRatio(minSize)

    return NSRect(
      x: midX - size.width / 2,
      y: midY - size.height / 2,
      width: size.width,
      height: size.height
    )
  }

  func constrain(in biggerRect: NSRect) -> NSRect {
    // new size
    var newSize = size
    if newSize.width > biggerRect.width || newSize.height > biggerRect.height {
      newSize = size.shrink(toSize: biggerRect.size)
    }
    // new origin
    var newOrigin = origin
    if newOrigin.x < biggerRect.origin.x {
      newOrigin.x = biggerRect.origin.x
    }
    if newOrigin.y < biggerRect.origin.y {
      newOrigin.y = biggerRect.origin.y
    }
    if newOrigin.x + newSize.width > biggerRect.origin.x + biggerRect.width {
      newOrigin.x = biggerRect.origin.x + biggerRect.width - newSize.width
    }
    if newOrigin.y + newSize.height > biggerRect.origin.y + biggerRect.height {
      newOrigin.y = biggerRect.origin.y + biggerRect.height - newSize.height
    }
    return NSRect(origin: newOrigin, size: newSize)
  }
}

extension NSPoint {
  func constrained(to rect: NSRect) -> NSPoint {
    return NSMakePoint(x.clamped(to: rect.minX...rect.maxX), y.clamped(to: rect.minY...rect.maxY))
  }
}

extension Array {
  subscript(at index: Index) -> Element? {
    if indices.contains(index) {
      return self[index]
    } else {
      return nil
    }
  }
}

extension NSMenu {
  @discardableResult
  func addItem(withTitle string: String, image: [String]? = nil,
               action selector: Selector? = nil, target: AnyObject? = nil,
               tag: Int? = nil, obj: Any? = nil, stateOn: Bool = false, enabled: Bool = true) -> NSMenuItem {
    let menuItem = NSMenuItem(title: string, action: selector, keyEquivalent: "")
    menuItem.tag = tag ?? -1
    menuItem.representedObject = obj
    menuItem.target = target
    menuItem.state = stateOn ? .on : .off
    menuItem.isEnabled = enabled
    
    if let image {
      menuItem.image = .sf(image)
    }
    
    self.addItem(menuItem)
    return menuItem
  }
}

extension CGFloat {
  var unifiedDouble: Double {
    get {
      return Double(copysign(1, self))
    }
  }
}

extension Double {
  func prettyFormat() -> String {
    let rounded = (self * 1000).rounded() / 1000
    if rounded.truncatingRemainder(dividingBy: 1) == 0 {
      return "\(Int(rounded))"
    } else {
      return "\(rounded)"
    }
  }

  /// Returns this value rounded half down to an integral value.
  ///
  /// For example 0.5 will be rounded to 0.0, 0.51 will be rounded to 1.0.
  /// - Note: This method is needed because at this time the Swift
  ///     [rounded](https://developer.apple.com/documentation/swift/double/rounded(_:)) method does not
  ///     support a [rounding rule](https://developer.apple.com/documentation/swift/floatingpointroundingrule)
  ///     for [rounding half down](https://en.wikipedia.org/wiki/Rounding#Rounding_half_down).
  /// - Returns: The integral value found by rounding this value.
  func roundedHalfDown() -> Double {
    let floor = floor(self)
    return self <= floor + 0.5 ? floor : ceil(self)
  }

  func roundedTo2Decimals() -> Double {
    let scaledUp = self * 1e2
    let scaledUpRounded = scaledUp.rounded(.up)
    let finalVal = scaledUpRounded / 1e2
    return finalVal
  }
  
  /// Formats this number as a decimal string, using the default locale.
  ///
  /// This should be used in most places where decimal numbers need to be printed. Do not rely on string interpolation alone
  /// because the number will not be localized.
  ///
  /// For example, if the user's locale formats numbers like `1.234.567,89` (in particular, using
  /// a comma to signify the decimal):
  /// ```
  /// let num: Double = 12.34
  /// let badStr = "Value is \(num)"                                // badStr will *always* be "Value is 12.34"
  /// let goodStr = "Value is \(num.groupedStringUpTo6Decimals)"  // goodStr will be "Value is 12,34"
  /// ```
  ///
  /// Currently the output string is limited to 6 digits after the decimal. This matches the precision used by mpv's APIs.
  var groupedStringUpTo6Decimals: String {
    return fmtDecimalGroupingMaxFractionDigits6.string(from: self as NSNumber) ?? "NaN"
  }
}

extension Comparable {
  func clamped(to range: ClosedRange<Self>) -> Self {
    if self < range.lowerBound {
      return range.lowerBound
    } else if self > range.upperBound {
      return range.upperBound
    } else {
      return self
    }
  }
}

// Formats a number to max 2 digits after the decimal, rounded, but will omit trailing zeroes, and no commas or other formatting for large numbers
fileprivate let fmtDecimalMaxFractionDigits2: NumberFormatter = {
  let fmt = NumberFormatter()
  fmt.numberStyle = .decimal
  fmt.usesGroupingSeparator = false
  fmt.maximumFractionDigits = 2
  return fmt
}()

/// Formatter for `Double`.
/// - Displays up to 6 digits after the decimal before rounding.
/// - Omits trailing zeroes.
/// - Uses grouping separator (e.g. comma) for large numbers.
fileprivate let fmtDecimalGroupingMaxFractionDigits6: NumberFormatter = {
  let fmt = NumberFormatter()
  fmt.numberStyle = .decimal
  fmt.usesGroupingSeparator = true
  fmt.minimumFractionDigits = 0
  fmt.maximumFractionDigits = 6
  fmt.usesSignificantDigits = false
  return fmt
}()

extension FloatingPoint {
  func clamped(to range: Range<Self>) -> Self {
    if self < range.lowerBound {
      return range.lowerBound
    } else if self >= range.upperBound {
      return range.upperBound.nextDown
    } else {
      return self
    }
  }

  /// Formats as String, rounding the number to 2 digits after the decimal
  var stringWithMaxFractionDigits2: String {
    return fmtDecimalMaxFractionDigits2.string(for: self)!
  }

}

extension NSColor {
  var mpvColorString: String {
    // Normalize to sRGB before extracting cmponents
    let rgb = self.usingColorSpace(.sRGB) ?? self

    var red: CGFloat = 0
    var green: CGFloat = 0
    var blue: CGFloat = 0
    var alpha: CGFloat = 0

    rgb.getRed(&red, green: &green, blue: &blue, alpha: &alpha)
    
    return "\(red)/\(green)/\(blue)/\(alpha)"
  }

  var hexString: String {
    guard let rgb = usingColorSpace(.sRGB) else { return "#000000" }
    let r = Int((rgb.redComponent * 255).rounded())
    let g = Int((rgb.greenComponent * 255).rounded())
    let b = Int((rgb.blueComponent * 255).rounded())
    return String(format: "#%02X%02X%02X", r, g, b)
  }

  convenience init?(mpvColorString str: String) {
    // mpv can return hex color string
    if str.starts(with: "#") {
      let hex = str.trimmingCharacters(in: CharacterSet(charactersIn: "#"))
      let scanner = Scanner(string: hex)
      var rgb: UInt64 = 0
      scanner.scanHexInt64(&rgb)

      // mpv hex colors are #RRGGBB (100% opaque) or #AARRGGBB (alpha first).
      let a = hex.count <= 6 ? 1.0 : Double((rgb >> 24) & 0xFF) / 255.0
      let r = Double((rgb >> 16) & 0xFF) / 255
      let g = Double((rgb >> 8) & 0xFF) / 255
      let b = Double(rgb & 0xFF) / 255

      self.init(red: r, green: g, blue: b, alpha: a)
    } else {
      let splitted = str.split(separator: "/").map { (seq) -> Double? in
        return Double(String(seq))
      }
      // check nil
      if (!splitted.contains {$0 == nil}) {
        if splitted.count == 3 {  // if doesn't have alpha value
          self.init(red: CGFloat(splitted[0]!), green: CGFloat(splitted[1]!), blue: CGFloat(splitted[2]!), alpha: CGFloat(1))
        } else if splitted.count == 4 {  // if has alpha value
          self.init(red: CGFloat(splitted[0]!), green: CGFloat(splitted[1]!), blue: CGFloat(splitted[2]!), alpha: CGFloat(splitted[3]!))
        } else {
          return nil
        }
      } else {
        return nil
      }
    }
  }
}

extension Data {
  var md5: String { Insecure.MD5.hash(data: self).map { String(format: "%02x", $0) }.joined() }

  var chksum64: UInt64 {
    return withUnsafeBytes {
      $0.bindMemory(to: UInt64.self).reduce(0, &+)
    }
  }

  init<T: BitwiseCopyable>(bytesOf thing: T) {
    var mutableThing = thing
    self.init(bytes: &mutableThing, count: MemoryLayout<T>.size)
  }
  
  init<T: BitwiseCopyable>(bytesOf thing: [T]) {
    self.init(bytes: thing, count: MemoryLayout<T>.size * thing.count)
  }
  
  func saveToFolder(_ url: URL, filename: String) -> URL? {
    let fileUrl = url.appendingPathComponent(filename)
    do {
      try self.write(to: fileUrl)
    } catch {
      Utility.showAlert("error_saving_file", arguments: ["data", filename])
      return nil
    }
    return fileUrl
  }
}

extension FileHandle {
  func read<T>(type: T.Type /* To prevent unintended specializations */) -> T? {
    let size = MemoryLayout<T>.size
    let data = readData(ofLength: size)
    guard data.count == size else {
      return nil
    }
    return data.withUnsafeBytes {
      $0.bindMemory(to: T.self).first!
    }
  }
}

extension String {
  var md5: String {
    get {
      return self.data(using: .utf8)!.md5
    }
  }

  var isDirectoryAsPath: Bool {
    get {
      var re = ObjCBool(false)
      FileManager.default.fileExists(atPath: self, isDirectory: &re)
      return re.boolValue
    }
  }

  var lowercasedPathExtension: String {
    return (self as NSString).pathExtension.lowercased()
  }

  var mpvFixedLengthQuoted: String {
    return "%\(count)%\(self)"
  }

  func equalsIgnoreCase(_ other: String) -> Bool {
    return localizedCaseInsensitiveCompare(other) == .orderedSame
  }

  var quoted: String {
    return "\"\(self)\""
  }

  mutating func deleteLast(_ num: Int) {
    removeLast(Swift.min(num, count))
  }

  func countOccurrences(of str: String, in range: Range<Index>?) -> Int {
    if let firstRange = self.range(of: str, options: [], range: range, locale: nil) {
      let nextRange = firstRange.upperBound..<self.endIndex
      return 1 + countOccurrences(of: str, in: nextRange)
    } else {
      return 0
    }
  }
}


extension CharacterSet {
  static let urlAllowed: CharacterSet = {
    var set = CharacterSet.urlHostAllowed
      .union(.urlUserAllowed)
      .union(.urlPasswordAllowed)
      .union(.urlPathAllowed)
      .union(.urlQueryAllowed)
      .union(.urlFragmentAllowed)
    set.insert(charactersIn: "%")
    return set
  }()
}


extension NSMenuItem {
  static let dummy = NSMenuItem(title: "Dummy", action: nil, keyEquivalent: "")
}


extension URL {
  /// A string representing the URL in the format mpv uses for
  /// [playlist/N/filename](https://mpv.io/manual/stable/#command-interface-playlist/n/filename].
  var mpvStr: String {
    guard isFileURL else {
      return absoluteString
    }
    guard #available(macOS 13.0, *) else {
      return path
    }
    return path(percentEncoded: false)
  }

  var creationDate: Date? {
    (try? resourceValues(forKeys: [.creationDateKey]))?.creationDate
  }

  var isExistingDirectory: Bool {
    return (try? self.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory ?? false
  }
}


extension NSTextField {
  func setHTMLValue(_ html: String) {
    let font = self.font ?? NSFont.systemFont(ofSize: NSFont.systemFontSize)
    let color = self.textColor ?? NSColor.labelColor
    if let data = html.data(using: .utf8), let str = NSMutableAttributedString(html: data,
                                                                               options: [.textEncodingName: "utf8"],
                                                                               documentAttributes: nil) {
      str.addAttributes([.font: font, .foregroundColor: color], range: NSMakeRange(0, str.length))
      self.attributedStringValue = str
    }
  }
}


extension NSFont {
  static func monospacedDigitFont(for size: NSControl.ControlSize) -> NSFont {
    let fontSize = NSFont.systemFontSize(for: size)
    return NSFont.monospacedDigitSystemFont(ofSize: fontSize, weight: .regular)
  }
}


extension NSImage {
  var cgImage: CGImage? {
    var rect = CGRect.init(origin: .zero, size: self.size)
    return self.cgImage(forProposedRect: &rect, context: nil, hints: nil)
  }

  func tinted(_ tintColor: NSColor) -> NSImage {
    guard self.isTemplate else { return self }

    let image = self.copy() as! NSImage
    image.lockFocus()

    tintColor.set()
    NSRect(origin: .zero, size: image.size).fill(using: .sourceAtop)

    image.unlockFocus()
    image.isTemplate = false

    return image
  }

  /// `cornerRadius`: if greater than 0, round the corners by this radius
  func resized(newWidth: Int, newHeight: Int, cornerRadius: CGFloat = 0) -> NSImage {
    if let cgImageNew = cgImage?.resized(newWidth: newWidth, newHeight: newHeight, cornerRadius: cornerRadius) {
      return NSImage(cgImage: cgImageNew, size: NSSize(width: newWidth, height: newHeight))
    }
    return self
  }

  func rounded() -> NSImage {
    let image = NSImage(size: size)
    image.lockFocus()

    let frame = NSRect(origin: .zero, size: size)
    NSBezierPath(ovalIn: frame).addClip()
    draw(at: .zero, from: frame, operation: .sourceOver, fraction: 1)

    image.unlockFocus()
    return image
  }

  static func maskImage(cornerRadius: CGFloat) -> NSImage {
    let image = NSImage(size: NSSize(width: cornerRadius * 2, height: cornerRadius * 2), flipped: false) { rectangle in
      let bezierPath = NSBezierPath(roundedRect: rectangle, xRadius: cornerRadius, yRadius: cornerRadius)
      NSColor.black.setFill()
      bezierPath.fill()
      return true
    }
    image.capInsets = NSEdgeInsets(top: cornerRadius, left: cornerRadius, bottom: cornerRadius, right: cornerRadius)
    return image
  }

  func rotate(_ degree: Int) -> NSImage {
    var degree = ((degree % 360) + 360) % 360
    guard degree % 90 == 0 && degree != 0 else { return self }
    // mpv's rotation is clockwise, NSAffineTransform's rotation is counterclockwise
    degree = 360 - degree
    let newSize = (degree == 180 ? self.size : NSMakeSize(self.size.height, self.size.width))
    let rotation = NSAffineTransform.init()
    rotation.rotate(byDegrees: CGFloat(degree))
    rotation.append(.init(translationByX: newSize.width / 2, byY: newSize.height / 2))

    let newImage = NSImage(size: newSize)
    newImage.lockFocus()
    rotation.concat()
    let rect = NSMakeRect(0, 0, self.size.width, self.size.height)
    let corner = NSMakePoint(-self.size.width / 2, -self.size.height / 2)
    self.draw(at: corner, from: rect, operation: .copy, fraction: 1)
    newImage.unlockFocus()
    return newImage
  }

  /// Try to find a SF Symbol. This function will iterate through the provided list of SF Symbol name list to and return the
  /// first available SF Symbol at runtime.
  ///
  /// Use this function only for stock SF Symbols and imported/customized symbols. If none of the names are found in the
  /// system symbol catalog, the list of strings will be used to search the bundled symbols. Preferably, use stock SF
  /// Symbols; the next tier is customized and imported SF Symbols; use a non-SF symbol only if absolutely necessary.
  ///
  /// - Parameters:
  ///   - names: A list name of the SF Symbol. The name requires higher SF Symbol version must be at front, with fallback SF Symbol
  ///   names at later indexes. If no candidate is available, a `nil` will be returned.
  ///   - configuration: The symbol configuration for the SF symbol. Optional.
  static func sf(_ names: [String], withConfiguration configuration: NSImage.SymbolConfiguration? = nil) -> NSImage? {
    for name in names {
      if let symbol = NSImage(systemSymbolName: name, accessibilityDescription: nil) {
        if let configuration, let configured = symbol.withSymbolConfiguration(configuration) {
          return configured
        }
        return symbol
      }
    }
    for name in names {
      if let symbol = NSImage(named: name) {
        if let configuration, let configured = symbol.withSymbolConfiguration(configuration) {
          return configured
        }
        return symbol
      }
    }
    return nil
  }

  /// This helper function should be used instead of the one above when possible.
  static func sf(_ names: String..., withConfiguration configuration: NSImage.SymbolConfiguration? = nil) -> NSImage? {
    sf(names, withConfiguration: configuration)
  }
}


extension NSVisualEffectView {
  func roundCorners(withRadius cornerRadius: CGFloat) {
    maskImage = .maskImage(cornerRadius: cornerRadius)
  }
}


extension NSBox {
  static func horizontalLine() -> NSBox {
    let box = NSBox(frame: NSRect(origin: .zero, size: NSSize(width: 100, height: 1)))
    box.boxType = .separator
    return box
  }
}


extension NSPasteboard.PasteboardType {
  static let nsURL = NSPasteboard.PasteboardType("NSURL")
  static let nsFilenames = NSPasteboard.PasteboardType("NSFilenamesPboardType")
  static let iinaPlaylistItem = NSPasteboard.PasteboardType("IINAPlaylistItem")
}


extension NSWindow.Level {
  static let iinaFloating = NSWindow.Level(NSWindow.Level.floating.rawValue - 1)
  static let iinaBlackScreen = NSWindow.Level(NSWindow.Level.mainMenu.rawValue + 1)
}

extension NSUserInterfaceItemIdentifier {
  static let isChosen = NSUserInterfaceItemIdentifier("IsChosen")
  static let trackId = NSUserInterfaceItemIdentifier("TrackId")
  static let trackName = NSUserInterfaceItemIdentifier("TrackName")
  static let key = NSUserInterfaceItemIdentifier("Key")
  static let value = NSUserInterfaceItemIdentifier("Value")
}

extension NSAppearance {
  convenience init?(iinaTheme theme: Preference.Theme) {
    switch theme {
    case .dark:
      self.init(named: .darkAqua)
    case .light:
      self.init(named: .aqua)
    default:
      return nil
    }
  }

  var isDark: Bool {
    return name == .darkAqua || name == .vibrantDark || name == .accessibilityHighContrastDarkAqua || name == .accessibilityHighContrastVibrantDark
  }

  // Performs the given closure with this appearance by temporarily making this the current appearance.
  func applyAppearanceFor<T>(_ closure: ()  -> T) -> T {
    var result: T?
    self.performAsCurrentDrawingAppearance {
      result = closure()
    }
    return result!
  }
}

extension NSScreen {
  /// [CGDirectDisplayID](https://developer.apple.com/documentation/CoreGraphics/CGDirectDisplayID) of the
  /// display associated with the screen.
  var displayId: CGDirectDisplayID? {
    let screenNumberKey = NSDeviceDescriptionKey(rawValue: "NSScreenNumber")
    return deviceDescription[screenNumberKey] as? CGDirectDisplayID
  }

  /// Log the given `NSScreen` object.
  /// 
  /// Due to issues with multiple monitors and how the screen to use for a window is selected detailed logging has been added in this
  /// area in case additional problems are encountered in the future.
  /// - Parameter label: Label to include in the log message.
  /// - Parameter screen: The `NSScreen` object to log.
  /// - Parameter details: Whether to include details about the screen (default `true`).
  /// - Parameter subsystem: The subsystem emitting this message.
  static func log(_ label: String, _ screen: NSScreen?, details: Bool = true,
                  subsystem: Logger.Subsystem = .general) {
    guard let screen else {
      Logger.log("\(label): nil", level: .warning, subsystem: subsystem)
      return
    }
    guard Logger.isEmitting(.debug) else { return }
    var message = "\(label), \(screen.localizedName)"
    if screen == NSScreen.main {
      message += " (main screen)"
    }
    if let displayId = screen.displayId {
      message += ", on display \(displayId)"
    }
    guard details else {
      Logger.log(message, subsystem: subsystem)
      return
    }
    message += ":"
    message += "\n  Frame: \(screen.frame), visible \(screen.visibleFrame)"
    message += "\n  \(formEDRMessage(screen))"
    Logger.log(message, subsystem: subsystem)
  }

  /// Log all screens.
  /// - Parameter subsystem: The subsystem emitting this message.
  static func logAll(subsystem: Logger.Subsystem = .general) {
    guard Logger.isEmitting(.debug) else { return }
    NSScreen.screens.enumerated().forEach { screen in
      NSScreen.log("NSScreen.screens[\(screen.offset)]", screen.element, subsystem: subsystem)
    }
  }

  /// Log EDR aspects of the given `NSScreen` object.
  /// - Parameter screen: The `NSScreen` object to log EDR aspects of.
  static func logEDR(_ label: String, _ screen: NSScreen?, subsystem: Logger.Subsystem = .general) {
    guard let screen else {
      Logger.log("\(label): nil", level: .warning, subsystem: subsystem)
      return
    }
    guard Logger.isEmitting(.debug) else { return }
    var message = "\(label), \(screen.localizedName):"
    message += "\n  \(formEDRMessage(screen))"
    Logger.log(message, subsystem: subsystem)
  }

  /// Return a string describing EDR aspects of the given screen.
  /// - Parameter screen: The `NSScreen` object to form EDR aspects of.
  /// - Returns: A string with EDR related details of the given screen for use in a log message.
  private static func formEDRMessage(_ screen: NSScreen) -> String {
    let maxPossibleEDR = screen.maximumPotentialExtendedDynamicRangeColorComponentValue
    let canEnableEDR = maxPossibleEDR > 1.0
    return """
      EDR: \(canEnableEDR ? "Supported" : "Not supported"), max potential \(maxPossibleEDR), \
      max current \(screen.maximumExtendedDynamicRangeColorComponentValue)
      """
  }
}

#if DEBUG
extension NSUserInterfaceLayoutDirection: @retroactive CustomStringConvertible {
  public var description: String {
    switch self {
    case .leftToRight: return "leftToRight"
    case .rightToLeft: return "rightToLeft"
    @unknown default: return String(self.rawValue)
    }
  }
}
#endif

extension NSWindow {

  /// Return the screen to use by default for this window.
  ///
  /// This method searches for a screen to use in this order:
  /// - `window!.screen` The screen where most of the window is on; it is `nil` when the window is offscreen.
  /// - `NSScreen.main` The screen containing the window that is currently receiving keyboard events.
  /// - `NSScreen.screens[0]` The primary screen of the user’s system.
  ///
  /// `PlayerCore` caches players along with their windows. This window may have been previously used on an external monitor
  /// that is no longer attached. In that case the `screen` property of the window will be `nil`.  Apple documentation is silent
  /// concerning when `NSScreen.main` is `nil`.  If that is encountered the primary screen will be used.
  ///
  /// - returns: The default `NSScreen` for this window
  func selectDefaultScreen() -> NSScreen {
    if screen != nil {
      return screen!
    }
    if NSScreen.main != nil {
      return NSScreen.main!
    }
    return NSScreen.screens[0]
  }
}

extension Process {
  @discardableResult
  static func run(_ cmd: [String], at currentDir: URL? = nil) -> (process: Process, stdout: Data, stderr: Data) {
    guard cmd.count > 0 else {
      fatalError("Process.launch: the command should not be empty")
    }

    let (stdout, stderr) = (Pipe(), Pipe())
    let process = Process()
    process.executableURL = URL(fileURLWithPath: cmd[0])
    process.currentDirectoryURL = currentDir
    process.arguments = [String](cmd.dropFirst())
    process.standardOutput = stdout
    process.standardError = stderr
    process.launch()
    let stdoutData = NSMutableData()
    let stderrData = NSMutableData()
    let readers = DispatchGroup()
    DispatchQueue.global(qos: .userInitiated).async(group: readers) {
      stdoutData.append(stdout.fileHandleForReading.readDataToEndOfFile())
    }
    DispatchQueue.global(qos: .userInitiated).async(group: readers) {
      stderrData.append(stderr.fileHandleForReading.readDataToEndOfFile())
    }
    process.waitUntilExit()
    readers.wait()

    return (process, stdoutData as Data, stderrData as Data)
  }
}

extension CGImage {
  var nsImage: NSImage { NSImage(cgImage: self, size: size) }
  var size: CGSize { CGSize(width: width, height: height) }

  /// `cornerRadius`: if greater than 0, round the corners by this radius
  func resized(newWidth: Int, newHeight: Int, cornerRadius: CGFloat = 0) -> CGImage {
    guard newWidth != width || newHeight != height else {
      return self
    }

    guard newWidth > 0, newHeight > 0 else {
      Logger.fatal("NSImage.resized: invalid width (\(newWidth)) or height (\(newHeight)) - both must be greater than 0")
    }

    // Use raw CoreGraphics calls instead of their NS equivalents. They are > 10x faster, and only downside is that the image's
    // dimensions must be integer values instead of decimals.
    let newImage = CGImage.buildBitmapImage(width: Int(newWidth), height: Int(newHeight)) { cgContext in
      let outputRect = CGRect(x: 0, y: 0, width: newWidth, height: newHeight)
      if cornerRadius > 0.0 {
        cgContext.beginPath()
        cgContext.addPath(CGPath(roundedRect: outputRect, cornerWidth: cornerRadius, cornerHeight: cornerRadius, transform: nil))
        cgContext.closePath()
        cgContext.clip()
      }
      cgContext.draw(self, in: outputRect)
    }

    return newImage
  }

  /// Builds a bitmap image efficiently using CoreGraphics APIs.
  ///
  /// If it's found useful for any more situations, should put in its own class
  static func buildBitmapImage(width: Int, height: Int, _ drawingCalls: (CGContext) -> Void) -> CGImage {
    guard let compositeImageRep = CGImage.makeNewImgRep(width: width, height: height) else {
      Logger.fatal("DrawImageInBitmapImageContext: Failed to create NSBitmapImageRep!")
    }

    guard let context = NSGraphicsContext(bitmapImageRep: compositeImageRep) else {
      Logger.fatal("DrawImageInBitmapImageContext: Failed to create NSGraphicsContext!")
    }

    context.cgContext.interpolationQuality = .high
    drawingCalls(context.cgContext)

    return compositeImageRep.cgImage!
  }

  /// Creates RGB image with alpha channel
  static func makeNewImgRep(width: Int, height: Int) -> NSBitmapImageRep? {
    return NSBitmapImageRep(
      bitmapDataPlanes: nil,
      pixelsWide: width,
      pixelsHigh: height,
      bitsPerSample: 8,
      samplesPerPixel: 4,
      hasAlpha: true,
      isPlanar: false,
      colorSpaceName: NSColorSpaceName.calibratedRGB,
      bytesPerRow: 0,
      bitsPerPixel: 0)
  }
}

extension CGSize {
  var heightInt: Int { Int(height) }
  var widthInt: Int { Int(width) }

  /// Crops the current size to fit within a target aspect ratio, reducing either the width or height to match the aspect ratio of the
  /// target rectangle.
  /// - Parameter targetAspect: A rectangle or size structure that contains the desired aspect ratio.
  /// - Returns: The cropped `NSSize` that fits within the given aspect ratio.
  func crop(withAspect targetAspect: CGFloat) -> NSSize {
    if aspect > targetAspect {  // self is wider, crop width, use same height
      return NSSize(width: round(height * targetAspect), height: height)
    } else {
      return NSSize(width: width, height: round(width / targetAspect))
    }
  }

  func getCropRect(withAspect aspect: CGFloat) -> NSRect {
    let croppedSize = crop(withAspect: aspect)
    let cropped = NSMakeRect(round((width - croppedSize.width) / 2),
                             round((height - croppedSize.height) / 2),
                             croppedSize.width,
                             croppedSize.height)
    return cropped
  }
}

/// Creates a repeating scheduled on the main run loop in `.common` mode, so it continues to fire
/// during UI tracking. Note that common mode is default + tracking, and `RunLoop.Mode.tracking` is
/// a special run loop mode that the system switches into when the user is actively interacting with
/// certain UI elements, including scrolling, dragging controls, holding on buttons, etc.
extension Timer {
  @discardableResult
  static func scheduledTimerInCommonMode(
    timeInterval ti: TimeInterval,
    target: Any,
    selector: Selector,
    userInfo: Any? = nil,
    repeats: Bool = true,
  ) -> Timer {
    let timer = Timer(timeInterval: ti, target: target, selector: selector, userInfo: userInfo, repeats: repeats)
    RunLoop.main.add(timer, forMode: .common)
    return timer
  }

  @discardableResult
  static func scheduledTimerInCommonMode(
    withTimeInterval interval: TimeInterval,
    repeats: Bool = true,
    block: @escaping (Timer) -> Void
  ) -> Timer {
    let timer = Timer(timeInterval: interval, repeats: repeats, block: block)
    RunLoop.main.add(timer, forMode: .common)
    return timer
  }
}

extension NSEvent {
  func inAnyOf(_ views: [NSView?]) -> Bool {
    return views.compactMap{ $0 }.contains { view in
      view.isMousePoint(view.convert(locationInWindow, from: nil), in: view.bounds)
    }
  }
}

#if DEBUG
extension DispatchQueue {

  /// Returns the label assigned to the current dispatch queue at creation time.
  ///
  /// This method is a Swift wrapper around the
  /// [dispatch_queue_get_label](https://developer.apple.com/documentation/dispatch/1452939-dispatch_queue_get_label)
  /// method.
  /// - Note: This method is intended only to be used when debugging IINA.
  /// - Returns: The label of the queue, or `nil` if the queue was not provided a label during initialization.
  static func currentQueueLabel() -> String? {
    let label = __dispatch_queue_get_label(nil)
    return String(cString: label, encoding: .utf8)
  }
}
#endif
