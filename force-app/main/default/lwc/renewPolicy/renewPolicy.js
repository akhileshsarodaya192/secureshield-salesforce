import { LightningElement, api } from 'lwc';
import { NavigationMixin } from 'lightning/navigation';
import { ShowToastEvent } from 'lightning/platformShowToastEvent';
import { CloseActionScreenEvent } from 'lightning/actions';
import { notifyRecordUpdateAvailable } from 'lightning/uiRecordApi';
import renewPolicy from '@salesforce/apex/RenewalService.renewPolicy';


export default class RenewPolicy extends NavigationMixin(LightningElement) {
    @api recordId;

    isLoading = false;
    error;

    handleCancel() {
        this.dispatchEvent(new CloseActionScreenEvent());
    }

    async handleRenew() {
        this.isLoading = true;
        this.error = undefined;
        try {
            const newPolicyId = await renewPolicy({ trackerId: this.recordId });

            await notifyRecordUpdateAvailable([{ recordId: this.recordId }]);

            this.dispatchEvent(
                new ShowToastEvent({
                    title: 'Policy Renewed',
                    message: 'Draft renewal policy created with Installment #1 ready for payment.',
                    variant: 'success'
                })
            );

            this.dispatchEvent(new CloseActionScreenEvent());

            if (newPolicyId) {
                this[NavigationMixin.Navigate]({
                    type: 'standard__recordPage',
                    attributes: {
                        recordId: newPolicyId,
                        objectApiName: 'Policy__c',
                        actionName: 'view'
                    }
                });
            }
        } catch (e) {
            this.error = e?.body?.message || e?.message || 'Unable to renew policy.';
        } finally {
            this.isLoading = false;
        }
    }
}