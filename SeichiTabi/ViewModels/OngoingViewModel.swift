//
//  OngoingViewModel.swift
//  SeichiTabi
//
//  Created by Rinko  on 2026/7/7.
//

import SwiftUI
import SwiftData

@MainActor
@Observable
final class OngoingViewModel {
    private(set) var activePlanID: UUID?
    var isPilgrimageStarted: Bool { activePlanID != nil }
    var checkInSpot: PilgrimageSpot?
    var errorMessage: String?
    private let statusSaver: PlanStatusSaveService

    init(statusSaver: PlanStatusSaveService? = nil) {
        self.statusSaver = statusSaver ?? PlanStatusSaveService()
    }

    @discardableResult
    func startPilgrimage(with plan: PilgrimagePlan?, in context: ModelContext) -> Bool {
        guard let plan, !plan.isCompleted, !plan.spots.isEmpty else { return false }
        guard save(.ongoing, for: plan, in: context) else { return false }
        checkInSpot = nil
        activePlanID = plan.id
        return true
    }

    func stopPilgrimage() {
        checkInSpot = nil
        activePlanID = nil
    }

    @discardableResult
    func completePilgrimage(_ plan: PilgrimagePlan, in context: ModelContext) -> Bool {
        guard save(.completed, for: plan, in: context) else { return false }
        if activePlanID == plan.id { stopPilgrimage() }
        return true
    }

    static func preferredPlan(from plans: [PilgrimagePlan]) -> PilgrimagePlan? {
        let available = plans.filter { !$0.isCompleted }.sorted {
            if $0.date != $1.date { return $0.date < $1.date }
            return $0.id.uuidString < $1.id.uuidString
        }
        return available.first(where: \.hasStarted) ?? available.first
    }

    private func save(_ status: PlanStatus, for plan: PilgrimagePlan, in context: ModelContext) -> Bool {
        do {
            try statusSaver.save(status, for: plan, in: context)
            errorMessage = nil
            return true
        } catch {
            errorMessage = "Your plan couldn't be saved. Please try again.\n\(error.localizedDescription)"
            return false
        }
    }

    func checkIn(_ spot: PilgrimageSpot) {
        guard !spot.isVisited else { return }
        checkInSpot = spot
    }
}
