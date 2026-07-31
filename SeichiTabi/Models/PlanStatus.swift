//
//  PlanStatus.swift
//  SeichiTabi
//
//  Created by Rinko  on 2026/7/7.
//
import Foundation

enum PlanStatus: Equatable, Sendable {
    case pending   // future trip
    case completed // completed trip
}
