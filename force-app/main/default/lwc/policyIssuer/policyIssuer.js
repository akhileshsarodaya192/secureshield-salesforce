import { LightningElement, api, track } from 'lwc';
import { NavigationMixin } from 'lightning/navigation';
import { ShowToastEvent } from 'lightning/platformShowToastEvent';
import { CloseActionScreenEvent } from 'lightning/actions';
import getContext from '@salesforce/apex/PolicyIssuanceController.getContext';
import issuePolicy from '@salesforce/apex/PolicyIssuanceController.issuePolicy';

export default class PolicyIssuer extends NavigationMixin(LightningElement) {
    _recordId;
    context;
    @track members = [];
    startDate;
    paymentFrequency = 'Annual';
    error;
    isLoading = false;

    @api
    get recordId() {
        return this._recordId;
    }

    set recordId(value) {
        this._recordId = value;
        if (value) {
            this.loadContext();
        }
    }

    get today() {
        const d = new Date();
        const pad = (n) => String(n).padStart(2, '0');
        return `${d.getFullYear()}-${pad(d.getMonth() + 1)}-${pad(d.getDate())}`;
    }

    get canIssue() {
        return this.context && !this.context.blockedReason && this.members.length > 0;
    }

    connectedCallback() {
        this.startDate = this.today;
    }

    async loadContext() {
        this.isLoading = true;
        this.error = undefined;
        try {
            this.context = await getContext({ opportunityId: this._recordId });
            if (!this.context.blockedReason) {
                this.initMembers(this.context.requiredMembers || 1);
            }
        } catch (e) {
            this.error = this.reduceError(e);
        } finally {
            this.isLoading = false;
        }
    }

    initMembers(count) {
        const rows = [];
        for (let i = 0; i < count; i++) {
            rows.push({
                key: `member-${i}`,
                number: i + 1,
                memberName: '',
                relationship: i === 0 ? 'Self' : '',
                dateOfBirth: '',
                gender: '',
                isPrimary: i === 0,
                isSmoker: false,
                hasPreExistingCondition: false,
                preExistingConditions: ''
            });
        }
        this.members = rows;
    }

    handleStartDateChange(event) {
        this.startDate = event.detail.value;
    }

    handleFrequencyChange(event) {
        this.paymentFrequency = event.detail.value;
    }

    handleMemberChange(event) {
        const idx = Number(event.target.dataset.index);
        const field = event.target.dataset.field;
        const value = event.detail.value;
        this.members = this.members.map((m, i) => (i === idx ? { ...m, [field]: value } : m));
    }

    handleMemberCheckbox(event) {
        const idx = Number(event.target.dataset.index);
        const field = event.target.dataset.field;
        const checked = event.target.checked;

        if (field === 'isPrimary' && checked) {
            this.members = this.members.map((m, i) => ({ ...m, isPrimary: i === idx }));
        } else {
            this.members = this.members.map((m, i) => {
                if (i !== idx) {
                    return m;
                }
                const updated = { ...m, [field]: checked };
                if (field === 'hasPreExistingCondition' && !checked) {
                    updated.preExistingConditions = '';
                }
                return updated;
            });
        }
    }

    async handleIssue() {
        if (!this.allInputsValid()) {
            return;
        }
        this.isLoading = true;
        this.error = undefined;
        try {
            const payload = JSON.parse(
                JSON.stringify(
                    this.members.map((m) => ({
                        memberName: m.memberName,
                        relationship: m.relationship,
                        dateOfBirth: m.dateOfBirth,
                        gender: m.gender,
                        isPrimary: Boolean(m.isPrimary),
                        isSmoker: Boolean(m.isSmoker),
                        hasPreExistingCondition: Boolean(m.hasPreExistingCondition),
                        preExistingConditions: m.preExistingConditions || null
                    }))
                )
            );

            const result = await issuePolicy({
                opportunityId: this._recordId,
                startDate: this.startDate,
                paymentFrequency: this.paymentFrequency,
                members: payload
            });

            this.dispatchEvent(
                new ShowToastEvent({
                    title: 'Policy Created - Draft',
                    message: `Policy ${result.policyNumber} created in ${result.status} status with ${result.memberCount} member(s). Record Installment #1 payment to activate.`,
                    variant: 'success'
                })
            );
            this.dispatchEvent(new CloseActionScreenEvent());
            this[NavigationMixin.Navigate]({
                type: 'standard__recordPage',
                attributes: {
                    recordId: result.policyId,
                    objectApiName: 'Policy__c',
                    actionName: 'view'
                }
            });
        } catch (e) {
            this.error = this.reduceError(e);
        } finally {
            this.isLoading = false;
        }
    }

    handleCancel() {
        this.dispatchEvent(new CloseActionScreenEvent());
    }

    allInputsValid() {
        const inputs = this.template.querySelectorAll('lightning-input, lightning-combobox');
        let valid = true;
        inputs.forEach((input) => {
            valid = input.reportValidity() && valid;
        });
        return valid;
    }

    reduceError(error) {
        if (error && error.body && error.body.message) {
            return error.body.message;
        }
        return (error && error.message) || 'Something went wrong while issuing the policy.';
    }
}