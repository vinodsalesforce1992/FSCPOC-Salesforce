public with sharing class DocumentUploadController {
    
    @AuraEnabled(cacheable=true)
public static Map<String, Object> getDocumentChecklist() {
    Map<String, Object> result = new Map<String, Object>();
    
    try {
        // Initialize with empty list to avoid null
        result.put('checklistItems', new List<ActionPlanItem>());
        result.put('accountId', null);
        result.put('actionPlanId', null);
        
        // Get current user's account
        User currentUser = [
            SELECT Id, ContactId, Contact.AccountId 
            FROM User 
            WHERE Id = :UserInfo.getUserId() 
            LIMIT 1
        ];
        
        if(currentUser.ContactId == null || currentUser.Contact.AccountId == null) {
            // Return empty result if no account
            return result;
        }
        
        Id accountId = currentUser.Contact.AccountId;
        result.put('accountId', accountId);
        
        // Get Action Plan for this account
        List<ActionPlan> plans = [
            SELECT Id, Name, StartDate
            FROM ActionPlan
            WHERE TargetId = :accountId
            ORDER BY CreatedDate DESC
            LIMIT 1
        ];
        
        if(!plans.isEmpty()) {
            // Get document checklist items
            List<ActionPlanItem> items = [
                SELECT Id, Name, 
                       ItemState,
                       IsRequired
                FROM ActionPlanItem
                WHERE ActionPlanId = :plans[0].Id
                ORDER BY CreatedDate
            ];
            
            result.put('checklistItems', items);
            result.put('actionPlanId', plans[0].Id);
        }
        
    } catch(Exception e) {
        // Log error but still return valid structure
        System.debug('Error in getDocumentChecklist: ' + e.getMessage());
        throw new AuraHandledException('Error loading documents: ' + e.getMessage());
    }
    
    return result;
}
    
    @AuraEnabled
    public static void markDocumentUploaded(Id checklistItemId, Id contentDocumentId) {
        try {
            // Link document to checklist item
            ContentDocumentLink cdl = new ContentDocumentLink(
                ContentDocumentId = contentDocumentId,
                LinkedEntityId = checklistItemId,
                ShareType = 'V'
            );
            insert cdl;
            
            // Update Action Plan Item with CORRECT field
            ActionPlanItem item = new ActionPlanItem(
                Id = checklistItemId,
                ItemState = 'Completed'  // CORRECT FIELD!
            );
            update item;
            
            // Check if all documents complete
            checkAllDocumentsComplete(checklistItemId);
            
        } catch(Exception e) {
            throw new AuraHandledException(e.getMessage());
        }
    }
    
    private static void checkAllDocumentsComplete(Id checklistItemId) {
        // Get the action plan
        ActionPlanItem currentItem = [
            SELECT ActionPlanId, ActionPlan.TargetId 
            FROM ActionPlanItem 
            WHERE Id = :checklistItemId
        ];
        
        // Check all document items using CORRECT field
        List<ActionPlanItem> allItems = [
            SELECT Id, ItemState, Name  // CORRECT FIELD!
            FROM ActionPlanItem
            WHERE ActionPlanId = :currentItem.ActionPlanId
        ];
        
        Boolean allComplete = true;
        for(ActionPlanItem item : allItems) {
            if(item.ItemState != 'Completed') {  // CORRECT FIELD!
                allComplete = false;
                break;
            }
        }
        
        if(allComplete) {
            // Update Account using STANDARD FSC field
            Account acc = new Account(
                Id = currentItem.ActionPlan.TargetId,
                FinServ__KYCStatus__c = 'Documents Received'  // OOTB FSC FIELD!
            );
            update acc;
            
            // Create compliance review task
            createComplianceTask(currentItem.ActionPlan.TargetId);
        }
    }
    
    private static void createComplianceTask(Id accountId) {
        Task reviewTask = new Task(
            WhatId = accountId,
            Subject = 'Review KYC Documents',
            Description = 'All documents uploaded. Please review for approval.',
            ActivityDate = Date.today().addDays(1),
            Priority = 'High',
            Status = 'Not Started'
        );
        insert reviewTask;
    }
    
    @AuraEnabled(cacheable=true)
    public static List<ContentDocument> getUploadedDocuments() {
        try {
            User currentUser = [
                SELECT Contact.AccountId 
                FROM User 
                WHERE Id = :UserInfo.getUserId()
            ];
            
            List<ContentDocumentLink> links = [
                SELECT ContentDocumentId, ContentDocument.Title, 
                       ContentDocument.FileType, ContentDocument.CreatedDate
                FROM ContentDocumentLink
                WHERE LinkedEntityId = :currentUser.Contact.AccountId
            ];
            
            List<ContentDocument> docs = new List<ContentDocument>();
            for(ContentDocumentLink link : links) {
                docs.add(link.ContentDocument);
            }
            return docs;
            
        } catch(Exception e) {
            throw new AuraHandledException(e.getMessage());
        }
    }
}