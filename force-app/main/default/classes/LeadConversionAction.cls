public class LeadConversionAction {
    
    @InvocableMethod(label='Convert Lead to Person Account' 
                     description='Converts a Lead to Person Account for Wealth Management')
    public static List<ConversionResult> convertLeads(List<ConversionRequest> requests) {
        
        List<ConversionResult> results = new List<ConversionResult>();
        
        for(ConversionRequest request : requests) {
            ConversionResult result = new ConversionResult();
            
            try {
                // STEP 1: Get the Lead record first
                Lead leadToConvert = [SELECT Id, FirstName, LastName, Company, 
                                     Status, IsConverted
                                     FROM Lead 
                                     WHERE Id = :request.leadId 
                                     AND IsConverted = false
                                     LIMIT 1];
                
                if(leadToConvert == null) {
                    result.isSuccess = false;
                    result.errorMessage = 'Lead not found or already converted';
                    results.add(result);
                    continue;
                }
                
                // STEP 2: Create Lead Convert object - MINIMAL SETTINGS ONLY
                Database.LeadConvert lc = new Database.LeadConvert();
                lc.setLeadId(request.leadId);
                lc.setConvertedStatus('Converted'); // Must be a valid converted status
                
                // IMPORTANT: For Person Accounts, DO NOT create Opportunity
                lc.setDoNotCreateOpportunity(true);
                
                // IMPORTANT: Do NOT set Account ID or any Account fields here
                // Let Salesforce create the Person Account automatically
                
                // STEP 3: Perform the conversion
                Database.LeadConvertResult lcResult = Database.convertLead(lc);
                
                if(lcResult.isSuccess()) {
                    result.isSuccess = true;
                    result.accountId = lcResult.getAccountId();
                    result.contactId = lcResult.getContactId();
                    
                    // STEP 4: NOW update the Account in a SEPARATE DML operation
                    if(result.accountId != null) {
                        try {
                            // Get the Person Account record type
                            RecordType rt = [SELECT Id FROM RecordType 
                                           WHERE SObjectType = 'Account' 
                                           AND DeveloperName = 'Wealth_Management_Client' 
                                           AND IsPersonType = true 
                                           LIMIT 1];
                            
                            // Update the Account with additional fields
                            Account acc = new Account(
                                Id = result.accountId,
                                RecordTypeId = rt.Id
                                // Add any other fields you need here
                                // FinServ__Status__c = 'Onboarding'
                            );
                            
                            update acc;
                            
                        } catch(Exception updateEx) {
                            // Log but don't fail the conversion
                            System.debug('Warning: Could not update account fields: ' + updateEx.getMessage());
                            result.warningMessage = 'Account created but some fields not updated: ' + updateEx.getMessage();
                        }
                    }
                    
                } else {
                    result.isSuccess = false;
                    result.errorMessage = 'Conversion failed: ';
                    for(Database.Error err : lcResult.getErrors()) {
                        result.errorMessage += err.getMessage() + '; ';
                    }
                }
                
            } catch(Exception e) {
                result.isSuccess = false;
                result.errorMessage = 'Exception: ' + e.getMessage() + ' - Line: ' + e.getLineNumber();
            }
            
            results.add(result);
        }
        
        return results;
    }
    
    // Input parameters from Flow
    public class ConversionRequest {
        @InvocableVariable(required=true)
        public Id leadId;
        
        @InvocableVariable
        public Id ownerId;
        
        @InvocableVariable
        public String accountRecordTypeId;
    }
    
    // Output parameters to Flow
    public class ConversionResult {
        @InvocableVariable
        public Boolean isSuccess;
        
        @InvocableVariable
        public Id accountId;
        
        @InvocableVariable
        public Id contactId;
        
        @InvocableVariable
        public String errorMessage;
        
        @InvocableVariable
        public String warningMessage;
    }
}