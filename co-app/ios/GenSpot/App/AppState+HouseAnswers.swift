import Foundation

/// The home questions asked before Lower risk ("Before Lower risk" on Check the openings and the
/// Place screen). Each one is saved with a scanned house, and the answer is worked out again if it
/// depends on it, like setAttachedGarage. See GreenGates.houseBlock for what each answer allows.
extension AppState {

    /// "Whole home in the plan?" Yes / No / Not sure. nil = not answered. Only Yes allows Lower
    /// risk (GreenGates.wholeHomeBlock).
    func setWholeHomeInPlan(_ answer: HouseModel.WholeHomeAnswer?) {
        guard house.wholeHomeInPlan != answer else { return }
        house.wholeHomeInPlan = answer
        if !usingDemoHouse { ScanStore.saveHouse(house) }
        refreshPredictionIfStale()
    }

    /// "Basement?" Yes / No. nil = not answered. Only No allows Lower risk
    /// (GreenGates.basementBlock).
    func setHasBasement(_ answer: Bool?) {
        guard house.hasBasement != answer else { return }
        house.hasBasement = answer
        if !usingDemoHouse { ScanStore.saveHouse(house) }
        refreshPredictionIfStale()
    }

    /// "Windows & doors as marked?" Yes / No. Yes remembers which openings are marked open right
    /// now, so changing the marks later asks again (GreenGates.openingsBlock). nil = not answered.
    func setOpeningsAsMarked(_ answer: Bool?) {
        let ids: [UUID]? = answer == true ? house.markedOpenOutsideIDs : nil
        guard house.openingsAsMarked != answer || house.openingsConfirmedOpenIDs != ids else { return }
        var h = house
        h.openingsAsMarked = answer
        h.openingsConfirmedOpenIDs = ids
        house = h
        if !usingDemoHouse { ScanStore.saveHouse(house) }
        refreshPredictionIfStale()
    }
}
