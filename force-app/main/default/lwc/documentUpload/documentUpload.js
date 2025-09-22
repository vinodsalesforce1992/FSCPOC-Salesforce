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
    wiredResult;

    @wire(getDocumentChecklist)
    wiredChecklist(result) {
        this.wiredResult = result;
        this.isLoading = true;
        
        if (result.data) {
            try {
                this.accountId = result.data.accountId;
                
                // Add null check for checklistItems
                if (result.data.checklistItems && Array.isArray(result.data.checklistItems)) {
                    this.checklistItems = result.data.checklistItems.map(item => ({
                        ...item,
                        displayStatus: this.getStatusLabel(item.ItemState),
                        isCompleted: item.ItemState === 'Completed'
                    }));
                } else {
                    // No checklist items found
                    this.checklistItems = [];
                    console.log('No checklist items found for this account');
                }
                
                this.hasError = false;
                this.errorMessage = '';
            } catch (error) {
                console.error('Error processing data:', error);
                this.hasError = true;
                this.errorMessage = 'Error loading documents: ' + error.message;
                this.checklistItems = [];
            }
        } else if (result.error) {
            console.error('Wire error:', result.error);
            this.hasError = true;
            this.errorMessage = 'Error loading checklist: ' + (result.error.body?.message || result.error.message || 'Unknown error');
            this.checklistItems = [];
        }
        
        this.isLoading = false;
    }
    
    getStatusLabel(itemState) {
        // Handle null/undefined itemState
        if (!itemState) {
            return 'Pending Upload';
        }
        
        const statusMap = {
            'Not Started': 'Pending Upload',
            'In Progress': 'In Progress',
            'Completed': 'Uploaded',
            'Skipped': 'Not Required'
        };
        return statusMap[itemState] || itemState;
    }

    handleUploadFinished(event) {
        const uploadedFiles = event.detail.files;
        const itemId = event.target.dataset.itemId;
        
        if (!itemId) {
            this.showToast('Error', 'Item ID not found', 'error');
            return;
        }
        
        markDocumentUploaded({ 
            checklistItemId: itemId,
            contentDocumentId: uploadedFiles[0].documentId
        })
        .then(() => {
            this.showToast('Success', 'Document uploaded successfully', 'success');
            return refreshApex(this.wiredResult);
        })
        .catch(error => {
            console.error('Upload error:', error);
            const message = error.body?.message || error.message || 'Error uploading document';
            this.showToast('Error', message, 'error');
        });
    }

    showToast(title, message, variant) {
        this.dispatchEvent(new ShowToastEvent({
            title: title,
            message: message,
            variant: variant
        }));
    }

    // Computed properties
    get hasChecklistItems() {
        return this.checklistItems && this.checklistItems.length > 0;
    }

    get noItemsMessage() {
        return 'No documents to upload. Your action plan may not have document checklist items.';
    }
}