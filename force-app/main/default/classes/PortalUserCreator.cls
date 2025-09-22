public class PortalUserCreator {
    
    @future
    public static void createUsers(List<Id> accountIds) {
        
        // Get accounts with PersonContactId
        List<Account> accounts = [
            SELECT Id, PersonContactId, PersonEmail, FirstName, LastName
            FROM Account 
            WHERE Id IN :accountIds
            AND PersonContactId != null
        ];
        
        if(accounts.isEmpty()) return;
        
        // Get the profile
        Profile communityProfile = [
            SELECT Id FROM Profile 
            WHERE Name = 'Wealth Management Client User' 
            LIMIT 1
        ];
        
        // Check for existing users
        Set<Id> contactIds = new Set<Id>();
        for(Account acc : accounts) {
            contactIds.add(acc.PersonContactId);
        }
        
        // Get existing users to avoid duplicates
        Set<Id> existingContactIds = new Set<Id>();
        for(User u : [SELECT ContactId FROM User WHERE ContactId IN :contactIds]) {
            existingContactIds.add(u.ContactId);
        }
        
        // Create users
        List<User> newUsers = new List<User>();
        
        for(Account acc : accounts) {
            // Skip if user exists
            if(existingContactIds.contains(acc.PersonContactId)) {
                continue;
            }
            
            // Create unique username
            String baseUsername = acc.PersonEmail + '.portal';
            String uniqueUsername = baseUsername;
            Integer counter = 1;
            
            // Ensure unique username
            while([SELECT COUNT() FROM User WHERE Username = :uniqueUsername] > 0) {
                uniqueUsername = baseUsername + counter;
                counter++;
            }
            
            User u = new User(
                ContactId = acc.PersonContactId,
                Username = uniqueUsername,
                Email = acc.PersonEmail,
                FirstName = acc.FirstName,
                LastName = acc.LastName,
                Alias = (acc.FirstName.substring(0,1) + acc.LastName).left(8),
                ProfileId = communityProfile.Id,
                EmailEncodingKey = 'UTF-8',
                LanguageLocaleKey = 'en_US',
                LocaleSidKey = 'en_US',
                TimeZoneSidKey = 'America/New_York',
                IsActive = true,
                CommunityNickname = acc.FirstName + acc.LastName + 
                                   DateTime.now().millisecond()
            );
            
            newUsers.add(u);
        }
        
        if(!newUsers.isEmpty()) {
            insert newUsers;
            
            // Send password reset emails
            for(User u : newUsers) {
                System.resetPassword(u.Id, true);
            }
        }
    }
}