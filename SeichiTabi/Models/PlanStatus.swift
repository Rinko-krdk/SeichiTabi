//
//  PlanStatus.swift
//  SeichiTabi
//
//  Created by Rinko  on 2026/7/7.
//
import Foundation

nonisolated enum PlanStatus: Equatable, Sendable {
    case pending   // future trip
    case ongoing   // started, including stopped sessions
    case completed // completed trip
}
