//
//  AnitabiBangumiResponse.swift
//  SeichiTabi
//
//  Created by Rinko  on 2026/08/17.
//

import Foundation

struct AnitabiBangumiResponse: Decodable {
    let id: Int
    let cn: String?
    let title: String
    let city: String?
    let cover: String?
    let geo: [Double]
    let litePoints: [AnitabiLitePoint]
}

struct AnitabiLitePoint: Decodable {
    let id: String
    let cn: String?
    let name: String
    let image: String?
    let ep: Int?
    let s: Int?
    let geo: [Double]
}
