import { LightningElement, api, wire } from 'lwc';
import { refreshApex } from '@salesforce/apex';
import { getRecord, getFieldValue, getRecordNotifyChange } from 'lightning/uiRecordApi';
import { ShowToastEvent } from 'lightning/platformShowToastEvent';
import getClaimDetails from '@salesforce/apex/ClaimController.getClaimDetails';
import adjudicate from '@salesforce/apex/ClaimController.adjudicate';
import settle from '@salesforce/apex/ClaimController.settle';
import CASE_CLAIM_FIELD from '@salesforce/schema/Case.Claim__c';

const REJECTION_OPTIONS = [
    { label: 'Policy Not Active', value: 'Policy Not Active' },
    { label: 'Premium Unpaid', value: 'Premium Unpaid' },
    { label: 'Waiting Period Not Completed', value: 'Waiting Period Not Completed' },
    { label: 'Pre-Existing Condition', value: 'Pre-Existing Condition' },
    { label: 'Excluded Treatment', value: 'Excluded Treatment or Damage' },
    { label: 'Coverage Limit Exhausted', value: 'Coverage Limit Exhausted' },
    { label: 'Incomplete Documents', value: 'Incomplete Documents' },
    { label: 'Suspected Fraud', value: 'Suspected Fraud' },
    { label: 'Late Intimation', value: 'Late Intimation' },
    { label: 'Non-Network Hospital', value: 'Non-Network Hospital' },
    { label: 'Other', value: 'Other' }
];

export default class ClaimAdjudicator extends LightningElement {
    @api recordId;
    @api objectApiName;

    rejectionOptions = REJECTION_OPTIONS;
    wiredResult;
    summary;
    approvedAmount;
    rejectionReason = '';
    seniorOverride = false;
    isBusy = false;

    claimIdToLoad;

    connectedCallback() {
        if (this.objectApiName === 'Claim__c') {
            this.claimIdToLoad = this.recordId;
        }
    }

    @wire(getRecord, { recordId: '$recordId', fields: [CASE_CLAIM_FIELD] })
    wiredCase({ data, error }) {
        if (this.objectApiName === 'Case' && data) {
            this.claimIdToLoad = getFieldValue(data, CASE_CLAIM_FIELD);
        } else if (error) {
            console.error('wiredCase error:', error);
        }
    }

    @wire(getClaimDetails, { claimId: '$claimIdToLoad' })
    wiredClaim(result) {
        this.wiredResult = result;
        if (result.data) {
            this.summary = result.data;
            if (this.approvedAmount === undefined || this.approvedAmount === null) {
                this.approvedAmount = result.data.claim.Approved_Amount__c ?? result.data.recommendedAmount;
            }
            if (!this.rejectionReason && result.data.claim.Rejection_Reason__c) {
                this.rejectionReason = result.data.claim.Rejection_Reason__c;
            }
        }
    }

    get claim() {
        return this.summary?.claim;
    }

    get hasData() {
        return Boolean(this.claim);
    }

    get isHighFraud() {
        return Boolean(this.summary?.highFraudRisk);
    }

    get canAdjudicate() {
        const status = this.claim?.Status__c;
        return status && status !== 'Paid' && status !== 'Closed';
    }

    get canSettle() {
        return this.claim?.Status__c === 'Approved';
    }

    handleAmountChange(event) {
        this.approvedAmount = event.target.value ? Number(event.target.value) : null;
    }

    handleReasonChange(event) {
        this.rejectionReason = event.detail.value;
    }

    handleOverrideChange(event) {
        this.seniorOverride = event.target.checked;
    }

    handleApprove() {
        this.runAdjudication('Approved');
    }

    handleQuery() {
        this.runAdjudication('Query Raised');
    }

    handleReject() {
        this.runAdjudication('Rejected');
    }

    async runAdjudication(decision) {
        this.isBusy = true;
        try {
            this.summary = await adjudicate({
                claimId: this.claimIdToLoad,
                decision,
                approvedAmount: this.approvedAmount,
                notes: this.rejectionReason,
                seniorOverride: this.seniorOverride
            });
            await refreshApex(this.wiredResult);
            this.notifyRecords();
            this.toast('Claim Updated', `Claim status updated to ${decision}.`, 'success');
        } catch (e) {
            this.toast('Adjudication Blocked', e?.body?.message || 'Unable to update claim.', 'error');
        } finally {
            this.isBusy = false;
        }
    }

    async handleSettle() {
        this.isBusy = true;
        try {
            this.summary = await settle({
                claimId: this.claimIdToLoad,
                settlementDate: null
            });
            await refreshApex(this.wiredResult);
            this.notifyRecords();
            this.toast('Claim Settled', 'Claim marked Paid and Policy remaining sum insured updated.', 'success');
        } catch (e) {
            this.toast('Settlement Error', e?.body?.message || 'Unable to settle claim.', 'error');
        } finally {
            this.isBusy = false;
        }
    }

    notifyRecords() {
        const records = [{ recordId: this.claimIdToLoad }];
        if (this.objectApiName === 'Case' && this.recordId) {
            records.push({ recordId: this.recordId });
        }
        getRecordNotifyChange(records);
    }

    toast(title, message, variant) {
        this.dispatchEvent(new ShowToastEvent({ title, message, variant }));
    }
}