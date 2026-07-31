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
    var activeAnime = "BanG Dream! MyGO!!!!!"
    var totalSpots = 5
    var completedCount = 1

    func startPilgrimage() {
        isPilgrimageStarted = true
    }

    func endPilgrimage() {
        isPilgrimageStarted = false
    }

    func checkInCurrentSpot() {
        if completedCount < totalSpots {
            completedCount += 1
        }
    }
}
