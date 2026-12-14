import { LightningElement, api, wire } from 'lwc';
import { refreshApex } from '@salesforce/apex';
import { ShowToastEvent } from 'lightning/platformShowToastEvent';
import getSummary from '@salesforce/apex/CommissionController.getSummary';
import changeStatus from '@salesforce/apex/CommissionController.changeStatus';

const STATUS_CLASS = {
    Accrued: 'slds-text-color_weak',
    Approved: 'slds-text-color_default',
    Paid: 'slds-text-color_success',
    'Clawed Back': 'slds-text-color_error'
};

export default class CommissionSummary extends LightningElement {
    @api recordId;

    summary;
    error;
    wiredResult;

    @wire(getSummary, { policyId: '$policyKey' })
    wiredSummary(result) {
        this.wiredResult = result;
        if (result.data) {
            this.summary = result.data;
            this.error = undefined;
        } else if (result.error) {
            this.summary = undefined;
            this.error = this.reduceError(result.error);
        }
    }

    get policyKey() {
        return this.recordId || null;
    }

    get title() {
        return this.summary ? this.summary.scope : 'Commission';
    }

    get columns() {
        const columns = [];
        if (!this.recordId) {
            columns.push({ label: 'Policy', fieldName: 'policyNumber', type: 'text' });
        }
        columns.push(
            { label: 'Commission', fieldName: 'name', type: 'text' },
            { label: 'Instalment', fieldName: 'installmentNumber', type: 'number', cellAttributes: { alignment: 'left' } },
            { label: 'Type', fieldName: 'commissionType', type: 'text' },
            { label: 'Premium', fieldName: 'premiumBasis', type: 'currency', typeAttributes: { currencyCode: 'INR' }, cellAttributes: { alignment: 'left' } },
            { label: 'Rate', fieldName: 'rateFraction', type: 'percent', typeAttributes: { minimumFractionDigits: 1 }, cellAttributes: { alignment: 'left' } },
            { label: 'Commission', fieldName: 'amount', type: 'currency', typeAttributes: { currencyCode: 'INR' }, cellAttributes: { alignment: 'left' } },
            { label: 'Status', fieldName: 'status', type: 'text', cellAttributes: { class: { fieldName: 'statusClass' } } },
            { type: 'action', typeAttributes: { rowActions: this.rowActions.bind(this) } }
        );
        return columns;
    }

    rowActions(row, doneCallback) {
        if (row.status === 'Accrued') {
            doneCallback([{ label: 'Approve', name: 'Approved' }]);
        } else if (row.status === 'Approved') {
            doneCallback([{ label: 'Mark paid', name: 'Paid' }]);
        } else {
            doneCallback([]);
        }
    }

    get rows() {
        if (!this.summary) {
            return [];
        }
        return this.summary.rows.map((row) => ({
            ...row,
            rateFraction: row.ratePercent == null ? null : row.ratePercent / 100,
            statusClass: STATUS_CLASS[row.status] || ''
        }));
    }

    get hasRows() {
        return this.rows.length > 0;
    }

    get tiles() {
        if (!this.summary) {
            return [];
        }
        return [
            { label: 'Accrued', value: this.summary.accruedTotal },
            { label: 'Approved', value: this.summary.approvedTotal },
            { label: 'Paid', value: this.summary.paidTotal },
            { label: 'Clawed back', value: this.summary.clawedBackTotal }
        ];
    }

    get months() {
        if (!this.summary) {
            return [];
        }
        return this.summary.months.map((month) => ({ ...month, key: month.monthStart }));
    }

    get hasMonths() {
        return this.months.length > 0;
    }

    async handleRowAction(event) {
        const newStatus = event.detail.action.name;
        try {
            await changeStatus({ commissionId: event.detail.row.id, newStatus });
            this.dispatchEvent(new ShowToastEvent({ title: 'Commission updated', message: `Marked ${newStatus}.`, variant: 'success' }));
            await refreshApex(this.wiredResult);
        } catch (e) {
            this.dispatchEvent(new ShowToastEvent({ title: 'Could not update', message: this.reduceError(e), variant: 'error' }));
        }
    }

    reduceError(error) {
        if (error && error.body && error.body.message) {
            return error.body.message;
        }
        return (error && error.message) || 'Something went wrong.';
    }
}
