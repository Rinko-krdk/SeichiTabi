//
//  OngoingViewModel.swift
//  SeichiTabi
//
//  Created by Rinko  on 2026/7/7.
//

import SwiftUI

@Observable
final class OngoingViewModel {
    var isPilgrimageStarted = false

    func startPilgrimage(with plan: PilgrimagePlan?) {
        guard plan != nil else { return }
        isPilgrimageStarted = true
    }

    func completePilgrimage(_ plan: PilgrimagePlan) {
        plan.isCompleted = true
        isPilgrimageStarted = false
    }

    func checkIn(_ spot: PilgrimageSpot) {
        spot.isVisited = true
    }
}
