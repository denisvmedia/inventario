/// What happens to one item over time.
enum Care {
    static let loans = APIOperation(.get, "/g/{groupSlug}/commodities/{commodityID}/loans")
    static let addLoan = APIOperation(.post, "/g/{groupSlug}/commodities/{commodityID}/loans")
    static let changeLoan = APIOperation(.patch, "/g/{groupSlug}/commodities/{commodityID}/loans/{loanID}")
    static let deleteLoan = APIOperation(.delete, "/g/{groupSlug}/commodities/{commodityID}/loans/{loanID}")
    static let returnLoan = APIOperation(.post, "/g/{groupSlug}/commodities/{commodityID}/loans/{loanID}/return")

    static let services = APIOperation(.get, "/g/{groupSlug}/commodities/{commodityID}/services")
    static let addService = APIOperation(.post, "/g/{groupSlug}/commodities/{commodityID}/services")
    static let changeService = APIOperation(.patch, "/g/{groupSlug}/commodities/{commodityID}/services/{serviceID}")
    static let deleteService = APIOperation(.delete, "/g/{groupSlug}/commodities/{commodityID}/services/{serviceID}")
    static let returnService = APIOperation(
        .post, "/g/{groupSlug}/commodities/{commodityID}/services/{serviceID}/return"
    )

    static let reminders = APIOperation(.get, "/g/{groupSlug}/commodities/{commodityID}/reminders")
    static let addReminder = APIOperation(.post, "/g/{groupSlug}/commodities/{commodityID}/reminders")
    static let changeReminder = APIOperation(.patch, "/g/{groupSlug}/reminders/{reminderID}")
    static let deleteReminder = APIOperation(.delete, "/g/{groupSlug}/reminders/{reminderID}")

    static let schedules = APIOperation(.get, "/g/{groupSlug}/commodities/{commodityID}/maintenance")
    static let addSchedule = APIOperation(.post, "/g/{groupSlug}/commodities/{commodityID}/maintenance")
    static let changeSchedule = APIOperation(.patch, "/g/{groupSlug}/maintenance/{scheduleID}")
    static let deleteSchedule = APIOperation(.delete, "/g/{groupSlug}/maintenance/{scheduleID}")
    static let finishSchedule = APIOperation(.post, "/g/{groupSlug}/maintenance/{scheduleID}/done")

    static let supplies = APIOperation(.get, "/g/{groupSlug}/commodities/{commodityID}/supplies")
    static let addSupply = APIOperation(.post, "/g/{groupSlug}/commodities/{commodityID}/supplies")
    static let changeSupply = APIOperation(.patch, "/g/{groupSlug}/commodities/{commodityID}/supplies/{supplyID}")
    static let deleteSupply = APIOperation(.delete, "/g/{groupSlug}/commodities/{commodityID}/supplies/{supplyID}")
}

/// What happens to all items of an inventory.
enum CareLists {
    static let upcoming = APIOperation(.get, "/g/{groupSlug}/upcoming")
    static let loans = APIOperation(.get, "/g/{groupSlug}/loans")
    static let services = APIOperation(.get, "/g/{groupSlug}/services")
    static let schedules = APIOperation(.get, "/g/{groupSlug}/maintenance")
}
