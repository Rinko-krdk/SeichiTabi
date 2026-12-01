//
//  PlanDetailViewModel.swift
//  SeichiTabi
//
//  Created by Rinko  on 2026/7/13.
//

import SwiftUI

@Observable
final class PlanDetailViewModel {
    enum SpotEntry: String, Identifiable {
        case manual
        case anitabi

        var id: String { rawValue }
    }

    var spotEntry: SpotEntry?
}
