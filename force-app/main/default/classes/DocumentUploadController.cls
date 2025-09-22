public with sharing class DocumentUploadController {
    
    // =========================================================================
    // METHOD 1: Get Document Checklist Items for Current User
    // =========================================================================
    @AuraEnabled(cacheable=true)
    public static Map<String, Object> getDocumentChecklist() {
        Map<String, Object> result = new Map<String, Object>();
        
        try {
            // Initialize result
            result.put('checklistItems', new List<sObject>());
            result.put('accountId', null);
            result.put('debugInfo', new Map<String, String>());
            
            // Get current user's account
            User currentUser = [
                SELECT Id, ContactId, Contact.AccountId, Username 
                FROM User 
                WHERE Id = :UserInfo.getUserId() 
                LIMIT 1
            ];
            
            System.debug('Current User: ' + currentUser.Username);
            result.put('debugInfo', new Map<String, String>{'username' => currentUser.Username});
            
            if(currentUser.ContactId == null || currentUser.Contact.AccountId == null) {
                System.debug('ERROR: No account found for user');
                result.put('errorMessage', 'No account associated with current user');
                return result;
            }
            
            Id accountId = currentUser.Contact.AccountId;
            result.put('accountId', accountId);
            System.debug('Account ID: ' + accountId);
            
            // OPTION 1: Try DocumentChecklistItem first (if it exists)
            if(Schema.getGlobalDescribe().containsKey('DocumentChecklistItem')) {
                System.debug('DocumentChecklistItem object exists');
                
                // Get all fields dynamically to avoid field errors
                String query = 'SELECT Id, Name';
                
                // Check which fields exist on DocumentChecklistItem
                Map<String, Schema.SObjectField> fieldMap = Schema.SObjectType.DocumentChecklistItem.fields.getMap();
                
                if(fieldMap.containsKey('Status')) {
                    query += ', Status';
                }
                if(fieldMap.containsKey('IsRequired')) {
                    query += ', IsRequired';
                }
                if(fieldMap.containsKey('ParentRecordId')) {
                    query += ', ParentRecordId';
                }
                if(fieldMap.containsKey('Parent__c')) {
                    query += ', Parent__c';
                }
                if(fieldMap.containsKey('DocumentType')) {
                    query += ', DocumentType';
                }
                
                query += ' FROM DocumentChecklistItem WHERE ';
                
                // Determine the parent field
                if(fieldMap.containsKey('ParentRecordId')) {
                    query += 'ParentRecordId = :accountId';
                } else if(fieldMap.containsKey('Parent__c')) {
                    query += 'Parent__c = :accountId';
                } else {
                    System.debug('WARNING: No parent field found on DocumentChecklistItem');
                    // Try to find through Action Plan
                    query += 'Id != null';  // Get all for debugging
                }
                
                query += ' ORDER BY Name';
                
                System.debug('Query: ' + query);
                List<sObject> docItems = Database.query(query);
                
                System.debug('Found ' + docItems.size() + ' DocumentChecklistItem records');
                
                if(!docItems.isEmpty()) {
                    result.put('checklistItems', docItems);
                    result.put('objectType', 'DocumentChecklistItem');
                    return result;
                }
            }
            
            // OPTION 2: Try ActionPlanItem if no DocumentChecklistItems found
            System.debug('Checking for ActionPlanItems...');
            
            List<ActionPlan> actionPlans = [
                SELECT Id, Name, TargetId
                FROM ActionPlan
                WHERE TargetId = :accountId
                ORDER BY CreatedDate DESC
                LIMIT 1
            ];
            
            if(!actionPlans.isEmpty()) {
                System.debug('Found Action Plan: ' + actionPlans[0].Name);
                
                // Build dynamic query for ActionPlanItem
                String apiQuery = 'SELECT Id, Name';
                
                Map<String, Schema.SObjectField> apiFieldMap = Schema.SObjectType.ActionPlanItem.fields.getMap();
                
                if(apiFieldMap.containsKey('ItemState')) {
                    apiQuery += ', ItemState';
                }
                if(apiFieldMap.containsKey('Status__c')) {
                    apiQuery += ', Status__c';
                }
                if(apiFieldMap.containsKey('IsRequired')) {
                    apiQuery += ', IsRequired';
                }
                if(apiFieldMap.containsKey('CompletedDate')) {
                    apiQuery += ', CompletedDate';
                }
                
                apiQuery += ' FROM ActionPlanItem WHERE ActionPlanId = \'' + actionPlans[0].Id + '\'';
                apiQuery += ' AND (Name LIKE \'%Document%\' OR Name LIKE \'%Government%\'';
                apiQuery += ' OR Name LIKE \'%Address%\' OR Name LIKE \'%Income%\'';
                apiQuery += ' OR Name LIKE \'%KYC%\' OR Name LIKE \'%Verification%\')';
                apiQuery += ' ORDER BY CreatedDate';
                
                System.debug('ActionPlanItem Query: ' + apiQuery);
                List<sObject> apiItems = Database.query(apiQuery);
                
                System.debug('Found ' + apiItems.size() + ' ActionPlanItem records');
                result.put('checklistItems', apiItems);
                result.put('objectType', 'ActionPlanItem');
            } else {
                System.debug('No Action Plans found for account');
                result.put('errorMessage', 'No document checklist items or action plans found');
            }
            
        } catch(Exception e) {
            System.debug('ERROR in getDocumentChecklist: ' + e.getMessage());
            System.debug('Stack trace: ' + e.getStackTraceString());
            result.put('errorMessage', e.getMessage());
            throw new AuraHandledException('Error: ' + e.getMessage() + ' (Line: ' + e.getLineNumber() + ')');
        }
        
        return result;
    }
    
    // =========================================================================
    // METHOD 2: Mark Document as Uploaded
    // =========================================================================
    @AuraEnabled
    public static Map<String, String> markDocumentUploaded(Id checklistItemId, Id contentDocumentId) {
        Map<String, String> result = new Map<String, String>();
        
        try {
            // First, create the content document link
            ContentDocumentLink cdl = new ContentDocumentLink(
                ContentDocumentId = contentDocumentId,
                LinkedEntityId = checklistItemId,
                ShareType = 'V',
                Visibility = 'AllUsers'
            );
            insert cdl;
            System.debug('Successfully created ContentDocumentLink');
            
            // Determine object type by ID prefix
            String idPrefix = String.valueOf(checklistItemId).substring(0, 3);
            System.debug('ID Prefix: ' + idPrefix);
            
            // Get object type from prefix
            String objectType = '';
            for(Schema.SObjectType objType : Schema.getGlobalDescribe().values()) {
                Schema.DescribeSObjectResult objDescribe = objType.getDescribe();
                if(objDescribe.getKeyPrefix() == idPrefix) {
                    objectType = objDescribe.getName();
                    break;
                }
            }
            
            System.debug('Object Type: ' + objectType);
            result.put('objectType', objectType);
            
            if(objectType == 'DocumentChecklistItem') {
                updateDocumentChecklistItem(checklistItemId);
                result.put('status', 'DocumentChecklistItem updated');
            } else if(objectType == 'ActionPlanItem') {
                updateActionPlanItem(checklistItemId);
                result.put('status', 'ActionPlanItem updated');
            } else {
                System.debug('WARNING: Unknown object type, skipping status update');
                result.put('status', 'Document linked but status not updated');
            }
            
            // Check if all documents are complete
            checkAllDocumentsComplete(checklistItemId, objectType);
            
        } catch(Exception e) {
            System.debug('ERROR in markDocumentUploaded: ' + e.getMessage());
            System.debug('Stack trace: ' + e.getStackTraceString());
            throw new AuraHandledException('Error: ' + e.getMessage() + ' (Line: ' + e.getLineNumber() + ')');
        }
        
        return result;
    }
    
    // =========================================================================
    // HELPER: Update DocumentChecklistItem
    // =========================================================================
    private static void updateDocumentChecklistItem(Id itemId) {
        try {
            // Query the existing record
            DocumentChecklistItem item = [
                SELECT Id, Name, Status
                FROM DocumentChecklistItem 
                WHERE Id = :itemId 
                LIMIT 1
            ];
            
            System.debug('Current Status: ' + item.Status);
            
            // Get valid picklist values
            Schema.DescribeFieldResult fieldResult = DocumentChecklistItem.Status.getDescribe();
            List<String> validStatuses = new List<String>();
            for(Schema.PicklistEntry pe : fieldResult.getPicklistValues()) {
                validStatuses.add(pe.getValue());
            }
            System.debug('Valid Status values: ' + validStatuses);
            
            // Set appropriate status
            if(validStatuses.contains('Completed')) {
                item.Status = 'Completed';
            } else if(validStatuses.contains('Uploaded')) {
                item.Status = 'Uploaded';
            } else if(validStatuses.contains('Complete')) {
                item.Status = 'Complete';
            } else if(!validStatuses.isEmpty()) {
                // Use the last value as it's likely the "done" status
                item.Status = validStatuses[validStatuses.size() - 1];
            }
            
            System.debug('Setting Status to: ' + item.Status);
            update item;
            System.debug('DocumentChecklistItem updated successfully');
            
        } catch(Exception e) {
            System.debug('ERROR updating DocumentChecklistItem: ' + e.getMessage());
            // Don't throw - we still linked the document
        }
    }
    
    // =========================================================================
    // HELPER: Update ActionPlanItem  
    // =========================================================================
    private static void updateActionPlanItem(Id itemId) {
        try {
            // Query the existing record
            ActionPlanItem item = [
                SELECT Id, Name, ItemState
                FROM ActionPlanItem 
                WHERE Id = :itemId 
                LIMIT 1
            ];
            
            System.debug('Current ItemState: ' + item.ItemState);
            
            // Get valid picklist values
            Schema.DescribeFieldResult fieldResult = ActionPlanItem.ItemState.getDescribe();
            List<String> validStates = new List<String>();
            for(Schema.PicklistEntry pe : fieldResult.getPicklistValues()) {
                validStates.add(pe.getValue());
            }
            System.debug('Valid ItemState values: ' + validStates);
            
            // Set appropriate state
            if(validStates.contains('Completed')) {
                item.ItemState = 'Completed';
            } else if(validStates.contains('Complete')) {
                item.ItemState = 'Complete';
            } else if(!validStates.isEmpty()) {
                // Use the last value as it's likely the "done" status
                item.ItemState = validStates[validStates.size() - 1];
            }
            
            System.debug('Setting ItemState to: ' + item.ItemState);
            update item;
            System.debug('ActionPlanItem updated successfully');
            
        } catch(Exception e) {
            System.debug('ERROR updating ActionPlanItem: ' + e.getMessage());
            // Don't throw - we still linked the document
        }
    }
    
    // =========================================================================
    // HELPER: Check if All Documents Complete
    // =========================================================================
    private static void checkAllDocumentsComplete(Id itemId, String objectType) {
        try {
            Id accountId = null;
            
            if(objectType == 'DocumentChecklistItem') {
                DocumentChecklistItem item = [
                    SELECT ParentRecordId 
                    FROM DocumentChecklistItem 
                    WHERE Id = :itemId
                ];
                accountId = item.ParentRecordId;
                
                // Check all items
                List<DocumentChecklistItem> allItems = [
                    SELECT Id, Status, IsRequired
                    FROM DocumentChecklistItem
                    WHERE ParentRecordId = :accountId
                    AND IsRequired = true
                ];
                
                Boolean allComplete = true;
                for(DocumentChecklistItem dci : allItems) {
                    if(dci.Status == null || 
                       (!dci.Status.contains('Complete') && !dci.Status.contains('Uploaded'))) {
                        allComplete = false;
                        break;
                    }
                }
                
                if(allComplete) {
                    updateAccountKYCStatus(accountId);
                }
                
            } else if(objectType == 'ActionPlanItem') {
                ActionPlanItem item = [
                    SELECT ActionPlanId, ActionPlan.TargetId 
                    FROM ActionPlanItem 
                    WHERE Id = :itemId
                ];
                accountId = item.ActionPlan.TargetId;
                
                // Check all items
                List<ActionPlanItem> allItems = [
                    SELECT Id, ItemState, Name
                    FROM ActionPlanItem
                    WHERE ActionPlanId = :item.ActionPlanId
                    AND (Name LIKE '%Document%' OR Name LIKE '%Government%' 
                         OR Name LIKE '%Address%' OR Name LIKE '%Income%')
                ];
                
                Boolean allComplete = true;
                for(ActionPlanItem api : allItems) {
                    if(api.ItemState == null || !api.ItemState.contains('Complete')) {
                        allComplete = false;
                        break;
                    }
                }
                
                if(allComplete) {
                    updateAccountKYCStatus(accountId);
                }
            }
            
        } catch(Exception e) {
            System.debug('ERROR in checkAllDocumentsComplete: ' + e.getMessage());
            // Don't throw - not critical
        }
    }
    
    // =========================================================================
    // HELPER: Update Account KYC Status
    // =========================================================================
    private static void updateAccountKYCStatus(Id accountId) {
        try {
            Account acc = new Account(Id = accountId);
            
            // Check if FSC field exists
            Map<String, Schema.SObjectField> fieldMap = Schema.SObjectType.Account.fields.getMap();
            
            if(fieldMap.containsKey('FinServ__KYC_Status__c')) {
                acc.put('FinServ__KYC_Status__c', 'Documents Received');
                System.debug('Updating FinServ__KYC_Status__c');
            } else if(fieldMap.containsKey('KYC_Status__c')) {
                acc.put('KYC_Status__c', 'Documents Received');
                System.debug('Updating KYC_Status__c');
            }
            
            update acc;
            System.debug('Account KYC status updated');
            
            // Create compliance task
            Task reviewTask = new Task(
                WhatId = accountId,
                Subject = 'Review KYC Documents',
                Description = 'All documents uploaded. Please review for approval.',
                ActivityDate = Date.today().addDays(1),
                Priority = 'High',
                Status = 'Not Started'
            );
            insert reviewTask;
            System.debug('Compliance review task created');
            
        } catch(Exception e) {
            System.debug('ERROR updating account: ' + e.getMessage());
        }
    }
}