//
//  PilgrimageImportRepository.swift
//  SeichiTabi
//
//  Created by Rinko  on 2026/08/17.
//

import Foundation

final class PilgrimageImportRepository {
    func makePlan(from response: AnitabiBangumiResponse) -> PilgrimagePlan {
        let plan = PilgrimagePlan(
            animeTitle: response.cn ?? response.title,
            destination: response.city ?? "",
            date: Date(),
            note: nil,
            isCompleted: false,
            coverImageURL: response.cover
        )
        
        plan.spots = makeSpots(from: response)
        return plan
    }
    
    func makeSpots(from response: AnitabiBangumiResponse) -> [PilgrimageSpot] {
        response.litePoints.compactMap { point in
            guard point.geo.count >= 2 else {
                return nil
            }
            
            return PilgrimageSpot(
                name: point.cn ?? point.name,
                address: response.city ?? "",
                latitude: point.geo[0],
                longitude: point.geo[1],
                imageURL: point.image
            )
        }
    }
}
