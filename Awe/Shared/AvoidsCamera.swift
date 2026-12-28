// SPDX-License-Identifier: GPL-3.0-only
import SwiftUI

extension View {
    /// iOS 17 无摄像头遮挡区接口，直接返回原视图
    func avoidsCamera() -> some View { self }
}
