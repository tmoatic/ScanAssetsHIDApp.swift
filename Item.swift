//
//  Item.swift
//  ScanAssetsHIDApp.swift
//
//  Created by Jason Bing on 8/25/25.
//

import Foundation
import SwiftData

@Model
final class Item {
    var timestamp: Date
    
    init(timestamp: Date) {
        self.timestamp = timestamp
    }
}
