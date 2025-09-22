import { LightningElement, track, wire } from 'lwc';
import { ShowToastEvent } from 'lightning/platformShowToastEvent';
import getDocumentChecklist from '@salesforce/apex/DocumentUploadController.getDocumentChecklist';
import markDocumentUploaded from '@salesforce/apex/DocumentUploadController.markDocumentUploaded';
import { refreshApex } from '@salesforce/apex';

export default class DocumentUpload extends LightningElement {
    @track checklistItems = [];
    @track isLoading = true;
    @track hasError = false;
    @track errorMessage = '';
    accountId;
    objectType; // Will be 'DocumentChecklistItem' or 'ActionPlanItem'
    wiredResult;

    @wire(getDocumentChecklist)
    wiredChecklist(result) {
        this.wiredResult = result;
        this.isLoading = true;
        
        if (result.data) {
            try {
                console.log('=== Document Upload Data Received ===');
                console.log('Raw data:', JSON.stringify(result.data));
                
                // Check for error message from Apex
                if (result.data.errorMessage) {
                    this.hasError = true;
                    this.errorMessage = result.data.errorMessage;
                    this.checklistItems = [];
                    this.isLoading = false;
                    return;
                }
                
                this.accountId = result.data.accountId;
                this.objectType = result.data.objectType;
                
                console.log('Account ID:', this.accountId);
                console.log('Object Type:', this.objectType);
                
                // Process checklist items based on object type
                if (result.data.checklistItems && Array.isArray(result.data.checklistItems)) {
                    this.checklistItems = result.data.checklistItems.map(item => {
                        // Determine status field based on object type
                        let status;
                        let isCompleted = false;
                        
                        if (this.objectType === 'DocumentChecklistItem') {
                            // DocumentChecklistItem uses Status field
                            status = item.Status || 'New';
                            isCompleted = status === 'Completed' || 
                                        status === 'Complete' || 
                                        status === 'Uploaded' || 
                                        status === 'Approved';
                        } else if (this.objectType === 'ActionPlanItem') {
                            // ActionPlanItem uses ItemState field
                            status = item.ItemState || 'Not Started';
                            isCompleted = status === 'Completed' || 
                                        status === 'Complete';
                        } else {
                            // Fallback - check for any status field
                            status = item.Status || item.ItemState || item.Status__c || 'Pending';
                            isCompleted = status.toLowerCase().includes('complete') || 
                                        status.toLowerCase().includes('uploaded');
                        }
                        
                        return {
                            ...item,
                            displayStatus: this.getStatusLabel(status),
                            isCompleted: isCompleted,
                            isPending: !isCompleted, // Add inverse for template
                            isUploading: false,
                            statusColor: this.getStatusColor(status),
                            rawStatus: status
                        };
                    });
                    
                    console.log('Processed items:', this.checklistItems.length);
                    console.log('Items:', JSON.stringify(this.checklistItems));
                } else {
                    this.checklistItems = [];
                    console.log('No checklist items found');
                }
                
                this.hasError = false;
                this.errorMessage = '';
                
            } catch (error) {
                console.error('Error processing data:', error);
                this.hasError = true;
                this.errorMessage = 'Error processing documents: ' + error.message;
                this.checklistItems = [];
            }
        } else if (result.error) {
            console.error('Wire service error:', result.error);
            this.hasError = true;
            this.errorMessage = this.getErrorMessage(result.error);
            this.checklistItems = [];
        }
        
        this.isLoading = false;
    }
    
    getStatusLabel(status) {
        if (!status) return 'Pending Upload';
        
        const statusMap = {
            // DocumentChecklistItem statuses
            'New': 'Pending Upload',
            'In Progress': 'In Progress',
            'Uploaded': '✓ Uploaded',
            'Completed': '✓ Completed',
            'Complete': '✓ Complete',
            'Approved': '✓ Approved',
            'Rejected': '⚠ Rejected - Please Reupload',
            
            // ActionPlanItem statuses
            'Not Started': 'Pending Upload',
            'In Progress': 'In Progress',
            'Completed': '✓ Completed',
            'Skipped': 'Skipped',
            'Cancelled': 'Cancelled'
        };
        
        return statusMap[status] || status;
    }
    
    getStatusColor(status) {
        if (!status) return 'slds-text-color_weak';
        
        const lowerStatus = status.toLowerCase();
        
        if (lowerStatus.includes('complete') || lowerStatus.includes('uploaded') || lowerStatus.includes('approved')) {
            return 'slds-text-color_success';
        } else if (lowerStatus.includes('reject')) {
            return 'slds-text-color_error';
        } else if (lowerStatus.includes('progress')) {
            return 'slds-text-color_default';
        }
        
        return 'slds-text-color_weak';
    }

    handleUploadFinished(event) {
        console.log('=== Upload Finished ===');
        
        const uploadedFiles = event.detail.files;
        const itemId = event.target.dataset.itemId;
        
        console.log('Item ID:', itemId);
        console.log('Uploaded files:', uploadedFiles);
        
        if (!itemId) {
            this.showToast('Error', 'Checklist item ID not found', 'error');
            return;
        }
        
        if (!uploadedFiles || uploadedFiles.length === 0) {
            this.showToast('Error', 'No file was uploaded', 'error');
            return;
        }
        
        // Show loading on the specific item
        const itemIndex = this.checklistItems.findIndex(item => item.Id === itemId);
        if (itemIndex !== -1) {
            this.checklistItems = [...this.checklistItems];
            this.checklistItems[itemIndex].isUploading = true;
        }
        
        // Call Apex to mark document as uploaded
        markDocumentUploaded({ 
            checklistItemId: itemId,
            contentDocumentId: uploadedFiles[0].documentId
        })
        .then(result => {
            console.log('Upload result:', result);
            this.showToast('Success', 'Document uploaded successfully', 'success');
            
            // Refresh the checklist to show updated status
            return refreshApex(this.wiredResult);
        })
        .catch(error => {
            console.error('Error in markDocumentUploaded:', error);
            
            // Reset uploading state
            if (itemIndex !== -1) {
                this.checklistItems = [...this.checklistItems];
                this.checklistItems[itemIndex].isUploading = false;
            }
            
            const errorMsg = this.getErrorMessage(error);
            this.showToast('Error', errorMsg, 'error');
        });
    }
    
    getErrorMessage(error) {
        if (error.body) {
            if (error.body.message) {
                return error.body.message;
            } else if (error.body.fieldErrors && error.body.fieldErrors.length > 0) {
                return error.body.fieldErrors[0].message;
            } else if (error.body.pageErrors && error.body.pageErrors.length > 0) {
                return error.body.pageErrors[0].message;
            }
        } else if (error.message) {
            return error.message;
        }
        return 'An unknown error occurred';
    }

    showToast(title, message, variant) {
        const evt = new ShowToastEvent({
            title: title,
            message: message,
            variant: variant,
            mode: variant === 'error' ? 'sticky' : 'dismissable'
        });
        this.dispatchEvent(evt);
    }

    // Computed properties
    get hasChecklistItems() {
        return this.checklistItems && this.checklistItems.length > 0;
    }
    
    get hasNoChecklistItems() {
        return !this.hasChecklistItems;
    }
    
    get isNotLoading() {
        return !this.isLoading;
    }
    
    get isNotError() {
        return !this.hasError;
    }

    get noItemsMessage() {
        if (this.accountId) {
            return 'No documents to upload at this time. If you believe this is an error, please contact your relationship manager.';
        } else {
            return 'Unable to load your account information. Please try logging out and back in, or contact support.';
        }
    }

    get allDocumentsUploaded() {
        return this.hasChecklistItems && 
               this.checklistItems.every(item => item.isCompleted);
    }

    get uploadProgress() {
        if (!this.hasChecklistItems) return 0;
        const completed = this.checklistItems.filter(item => item.isCompleted).length;
        return Math.round((completed / this.checklistItems.length) * 100);
    }
    
    get progressVariant() {
        const progress = this.uploadProgress;
        if (progress === 100) return 'success';
        if (progress >= 50) return 'base';
        return 'warning';
    }
    
    get remainingDocuments() {
        return this.checklistItems.filter(item => !item.isCompleted).length;
    }
    
    get hasRemainingDocuments() {
        return this.remainingDocuments > 0;
    }
    
    get uploadedDocuments() {
        return this.checklistItems.filter(item => item.isCompleted).length;
    }
    
    get totalDocuments() {
        return this.checklistItems.length;
    }
}