import { LightningElement, wire } from 'lwc';
import { CurrentPageReference } from 'lightning/navigation';
import { ShowToastEvent } from 'lightning/platformShowToastEvent';
import getQuoteDetails from '@salesforce/apex/QuotePaymentController.getQuoteDetails';
import processPayment from '@salesforce/apex/QuotePaymentController.processPayment';

export default class QuotePaymentPage extends LightningElement {
    quoteId;
    quote;
    error;
    isLoading = true;
    isProcessing = false;
    paymentCompleted = false;

    paymentMethod = 'UPI';
    transactionRef = '';

    get paymentMethodOptions() {
        return [
            { label: 'UPI', value: 'UPI' },
            { label: 'Net Banking', value: 'Net Banking' },
            { label: 'Credit Card', value: 'Credit Card' },
            { label: 'Debit Card', value: 'Debit Card' },
            { label: 'Auto-Debit', value: 'Auto-Debit' }
        ];
    }

    get isPaid() {
        return this.paymentCompleted || (this.quote && this.quote.paymentCompleted);
    }

    get showPaymentForm() {
        return this.quote && !this.isPaid && !this.isLoading;
    }

    @wire(CurrentPageReference)
    getStateParameters(pageRef) {
        if (pageRef?.state?.quoteId) {
            this.quoteId = pageRef.state.quoteId;
        } else {
            this.isLoading = false;
            this.error = 'No Quote ID found in the URL. Please use the link from your SecureShield email.';
        }
    }

    @wire(getQuoteDetails, { quoteId: '$quoteId' })
    wiredQuote({ data, error }) {
        if (!this.quoteId) {
            return;
        }
        this.isLoading = false;
        if (data) {
            this.quote = data;
            this.error = undefined;
        } else if (error) {
            this.quote = undefined;
            this.error = error?.body?.message || 'Unable to load quote details.';
        }
    }

    handleChange(event) {
        const { name, value } = event.target;
        this[name] = value;
    }

    async handlePay() {
        this.isProcessing = true;
        this.error = undefined;

        try {
            await processPayment({
                quoteId: this.quoteId,
                paymentMethod: this.paymentMethod,
                transactionRef: this.transactionRef
            });
            this.paymentCompleted = true;
            this.dispatchEvent(new ShowToastEvent({
                title: 'Payment Successful',
                message: 'Your SecureShield policy is now active!',
                variant: 'success'
            }));
        } catch (err) {
            this.error = err?.body?.message || 'Payment processing failed. Please try again.';
        } finally {
            this.isProcessing = false;
        }
    }
}