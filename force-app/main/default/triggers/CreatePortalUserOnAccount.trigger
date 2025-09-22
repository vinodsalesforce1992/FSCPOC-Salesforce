trigger CreatePortalUserOnAccount on Account (after insert) {
    
    // Collect Account IDs that need portal users
    List<Id> accountIdsForPortal = new List<Id>();
    
    for(Account acc : Trigger.new) {
        // Only for Person Accounts of Wealth Management type
        if(acc.IsPersonAccount && 
           acc.RecordType.DeveloperName == 'Wealth_Management_Client' &&
           acc.PersonEmail != null) {
            accountIdsForPortal.add(acc.Id);
        }
    }
    
    // Call future method if we have accounts to process
    if(!accountIdsForPortal.isEmpty()) {
        PortalUserCreator.createUsers(accountIdsForPortal);
    }
}