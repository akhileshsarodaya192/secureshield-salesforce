import { LightningElement, api, wire } from 'lwc';
import { refreshApex } from '@salesforce/apex';
import { notifyRecordUpdateAvailable } from 'lightning/uiRecordApi';
import { ShowToastEvent } from 'lightning/platformShowToastEvent';
import getSchedule from '@salesforce/apex/PaymentController.getSchedule';
import recordPayment from '@salesforce/apex/PaymentController.recordPayment';

const COLUMNS = [
    { label: '#', fieldName: 'installmentNumber', type: 'number', initialWidth: 60, cellAttributes: { alignment: 'left' } },
    { label: 'Due Date', fieldName: 'dueDate', type: 'date-local', typeAttributes: { day: '2-digit', month: 'short', year: 'numeric' } },
    { label: 'Amount', fieldName: 'amount', type: 'currency', typeAttributes: { currencyCode: 'INR' }, cellAttributes: { alignment: 'left' } },
    { label: 'Late Fee', fieldName: 'lateFee', type: 'currency', typeAttributes: { currencyCode: 'INR' }, cellAttributes: { alignment: 'left' } },
    { label: 'Status', fieldName: 'status', type: 'text', cellAttributes: { class: { fieldName: 'statusClass' } } },
    { label: 'Paid On', fieldName: 'paidDate', type: 'date-local', typeAttributes: { day: '2-digit', month: 'short', year: 'numeric' } },
    { label: 'Method', fieldName: 'paymentMethod', type: 'text' },
    { label: 'Transaction ID', fieldName: 'transactionId', type: 'text' }
];

export default class PaymentSchedule extends LightningElement {
    @api recordId;

    columns = COLUMNS;
    schedule;
    error;
    wiredResult;

    showModal = false;
    paymentMethod;
    reference = '';
    modalError;
    isSaving = false;

    @wire(getSchedule, { policyId: '$recordId' })
    wiredSchedule(result) {
        this.wiredResult = result;
        if (result.data) {
            this.schedule = result.data;
            this.error = undefined;
        } else if (result.error) {
            this.schedule = undefined;
            this.error = this.reduceError(result.error);
        }
    }

    get hasRows() {
        return this.schedule && this.schedule.rows.length > 0;
    }

    get progressPercent() {
        if (!this.schedule || !this.schedule.totalCount) {
            return 0;
        }
        return Math.round((this.schedule.paidCount / this.schedule.totalCount) * 100);
    }

    get progressLabel() {
        return `${this.schedule.paidCount} of ${this.schedule.totalCount} instalments paid`;
    }

    get nextRow() {
        if (!this.schedule || !this.schedule.nextPaymentId) {
            return undefined;
        }
        return this.schedule.rows.find((row) => row.paymentId === this.schedule.nextPaymentId);
    }

    get nextTitle() {
        const row = this.nextRow;
        return row ? `Installment ${row.installmentNumber}` : '';
    }

    get nextAmount() {
        return this.nextRow ? this.nextRow.totalDue : 0;
    }

    get hasLateFee() {
        return this.nextRow && this.nextRow.lateFee > 0;
    }

    get payDisabled() {
        return !this.schedule || !this.schedule.canPay;
    }

    get referenceRequired() {
        return this.schedule && this.schedule.referenceMethods.includes(this.paymentMethod);
    }

    get referenceHelp() {
        return this.referenceRequired
            ? 'Required for this method'
            : 'Optional. A transaction ID is generated if left blank';
    }

    handleOpen() {
        this.paymentMethod = undefined;
        this.reference = '';
        this.modalError = undefined;
        this.showModal = true;
    }

    handleClose() {
        if (!this.isSaving) {
            this.showModal = false;
        }
    }

    handleMethodChange(event) {
        this.paymentMethod = event.detail.value;
    }

    handleReferenceChange(event) {
        this.reference = event.detail.value;
    }

    async handleConfirm() {
        const inputs = this.template.querySelectorAll('lightning-combobox, lightning-input');
        let valid = true;
        inputs.forEach((input) => {
            valid = input.reportValidity() && valid;
        });
        if (!valid) {
            return;
        }

        this.isSaving = true;
        this.modalError = undefined;
        try {
            const result = await recordPayment({
                paymentId: this.schedule.nextPaymentId,
                paymentMethod: this.paymentMethod,
                reference: this.reference || null
            });
            this.showModal = false;
            const activated = result.policyActivated ? ' The policy is now Active.' : '';
            this.dispatchEvent(
                new ShowToastEvent({
                    title: `Installment ${result.installmentNumber} paid`,
                    message: `Transaction ${result.transactionId}.${activated}`,
                    variant: 'success'
                })
            );
            await refreshApex(this.wiredResult);
            // Refresh the rest of the Policy page (status, next due date)
            await notifyRecordUpdateAvailable([{ recordId: this.recordId }]);
        } catch (e) {
            this.modalError = this.reduceError(e);
        } finally {
            this.isSaving = false;
        }
    }

    reduceError(error) {
        if (error && error.body && error.body.message) {
            return error.body.message;
        }
        return (error && error.message) || 'Something went wrong.';
    }
}
