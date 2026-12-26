//
//  Aspect.swift
//  iina
//
//  Created by lhc on 2/9/16.
//  Copyright © 2016 lhc. All rights reserved.
//

import Cocoa

class Aspect: NSObject {

  private var size: NSSize

  var width: CGFloat {
    get {
      return size.width
    }
    set {
      size.width = newValue
    }
  }

  var height: CGFloat {
    get {
      return size.height
    }
    set {
      size.height = newValue
    }
  }

  var value: CGFloat {
    get {
      return size.width / size.height
    }
  }

  init(size: NSSize) {
    self.size = size
  }

  init?(string: String) {
    guard Regex.aspect.matches(string) else { return nil }
    let wh = string.components(separatedBy: ":")
    // Return nil (rather than an Aspect with an unset or degenerate size) whenever a valid
    // ratio cannot be formed. Both dimensions must parse and be positive, so `value`
    // (width / height) is always finite and non-zero for any non-nil Aspect.
    guard wh.count == 2,
          let cropW = Float(wh[0]), let cropH = Float(wh[1]),
          cropW > 0, cropH > 0 else {
      return nil
    }
    self.size = NSMakeSize(CGFloat(cropW), CGFloat(cropH))
  }

}
