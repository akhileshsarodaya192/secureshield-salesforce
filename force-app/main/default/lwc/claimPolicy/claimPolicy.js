import { LightningElement, api, wire } from 'lwc';
import { ShowToastEvent } from 'lightning/platformShowToastEvent';
import { NavigationMixin } from 'lightning/navigation';
import { RefreshEvent } from 'lightning/refresh';
import getPolicyContext from '@salesforce/apex/ClaimPolicyController.getPolicyContext';
import submitClaim from '@salesforce/apex/ClaimPolicyController.submitClaim';

export default class ClaimPolicy extends NavigationMixin(LightningElement) {
    @api recordId;

    context;
    error;
    isLoading = true;
    isSubmitting = false;

    claimType = 'Reimbursement';
    insuredPartyId = '';
    coverageId = '';
    partnerId = '';
    claimedAmount = null;
    preAuthAmount = null;
    incidentDate = new Date().toISOString().split('T')[0];
    dischargeDate = null;
    diagnosis = '';

    get claimTypeOptions() {
        return [
            { label: 'Reimbursement', value: 'Reimbursement' },
            { label: 'Cashless', value: 'Cashless' }
        ];
    }

    get isCashless() {
        return this.claimType === 'Cashless';
    }

    get isSubmitDisabled() {
        return this.isSubmitting || !this.context || !this.context.isActive;
    }

    @wire(getPolicyContext, { policyId: '$recordId' })
    wiredPolicyContext({ data, error }) {
        this.isLoading = false;
        if (data) {
            this.context = data;
            this.error = undefined;
            if (!this.insuredPartyId && data.insuredParties?.length > 0) {
                this.insuredPartyId = data.insuredParties[0].value;
            }
            if (!this.coverageId && data.coverages?.length > 0) {
                this.coverageId = data.coverages[0].value;
            }
        } else if (error) {
            this.context = undefined;
            this.error = this.extractError(error);
        }
    }

    handleInputChange(event) {
        const { name, value } = event.target;
        this[name] = value;
    }

    handleReset() {
        this.claimType = 'Reimbursement';
        this.partnerId = '';
        this.claimedAmount = null;
        this.preAuthAmount = null;
        this.incidentDate = new Date().toISOString().split('T')[0];
        this.dischargeDate = null;
        this.diagnosis = '';
    }

    async handleSubmit() {
        const inputs = [...this.template.querySelectorAll('lightning-input, lightning-combobox, lightning-textarea')];
        const allValid = inputs.reduce((valid, cmp) => {
            cmp.reportValidity();
            return valid && cmp.checkValidity();
        }, true);

        if (!allValid) {
            return;
        }

        this.isSubmitting = true;
        this.error = undefined;

        try {
            const newClaim = await submitClaim({
                policyId: this.recordId,
                insuredPartyId: this.insuredPartyId || null,
                coverageId: this.coverageId || null,
                partnerId: this.isCashless ? (this.partnerId || null) : null,
                claimType: this.claimType,
                incidentDate: this.incidentDate,
                dischargeDate: this.dischargeDate || null,
                claimedAmount: this.claimedAmount ? Number(this.claimedAmount) : null,
                preAuthAmount: this.isCashless && this.preAuthAmount ? Number(this.preAuthAmount) : null,
                diagnosis: this.diagnosis || null
            });

            this.dispatchEvent(new ShowToastEvent({
                title: 'Claim Submitted',
                message: `Claim ${newClaim.Name} created with status ${newClaim.Status__c}.`,
                variant: 'success'
            }));

            this.dispatchEvent(new RefreshEvent());
            this.handleReset();

            this[NavigationMixin.Navigate]({
                type: 'standard__recordPage',
                attributes: {
                    recordId: newClaim.Id,
                    objectApiName: 'Claim__c',
                    actionName: 'view'
                }
            });
        } catch (err) {
            this.error = this.extractError(err);
            this.dispatchEvent(new ShowToastEvent({
                title: 'Unable to Submit Claim',
                message: this.error,
                variant: 'error'
            }));
        } finally {
            this.isSubmitting = false;
        }
    }

    extractError(error) {
        if (error?.body?.message) {
            return error.body.message;
        }
        if (Array.isArray(error?.body) && error.body.length > 0) {
            return error.body.map(e => e.message).join(', ');
        }
        return error?.message || 'An unexpected error occurred.';
    }
}