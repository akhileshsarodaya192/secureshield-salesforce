import { LightningElement, api, wire } from 'lwc';
import { NavigationMixin } from 'lightning/navigation';
import { ShowToastEvent } from 'lightning/platformShowToastEvent';
import { CloseActionScreenEvent } from 'lightning/actions';
import { notifyRecordUpdateAvailable } from 'lightning/uiRecordApi';
import { RefreshEvent } from 'lightning/refresh';
import getOptions from '@salesforce/apex/QuoteController.getOptions';
import getQuote from '@salesforce/apex/QuoteController.getQuote';
import saveQuote from '@salesforce/apex/QuoteController.saveQuote';
import sendQuote from '@salesforce/apex/QuoteDeliveryController.sendQuote';

const FLOATER = 'Family Floater';
const OPPORTUNITY_PREFIX = '006';

export default class QuoteBuilder extends NavigationMixin(LightningElement) {
    // Filled in automatically on a record page or in a quick action
    @api recordId;

    planTier;
    coverType;
    region;
    eldestAge;
    memberCount = 2;

    planTierOptions = [];
    coverTypeOptions = [];
    regionOptions = [];

    quote;
    savedQuoteId;
    error;
    isLoading = false;
    isSendingQuote = false;

    @wire(getOptions)
    wiredOptions({ data, error }) {
        if (data) {
            this.planTierOptions = data.planTiers;
            this.coverTypeOptions = data.coverTypes;
            this.regionOptions = data.regions;
        } else if (error) {
            this.error = this.reduceError(error);
        }
    }

    get isFloater() {
        return this.coverType === FLOATER;
    }

    get ageLabel() {
        return this.isFloater ? "Eldest member's age" : 'Age';
    }

    get canSave() {
        return !!this.quote && !!this.recordId && this.recordId.startsWith(OPPORTUNITY_PREFIX);
    }

    get monthlyPremium() {
        return this.quote ? this.quote.premium / 12 : 0;
    }

    handleChange(event) {
        const field = event.target.dataset.field;
        this[field] = event.detail.value;
        // An old quote must not stay on screen after an input changes
        this.quote = undefined;
        this.savedQuoteId = undefined;
        this.error = undefined;
    }

    async handleGetQuote() {
        if (!this.allInputsValid()) {
            return;
        }
        this.isLoading = true;
        this.error = undefined;
        this.quote = undefined;
        this.savedQuoteId = undefined;
        try {
            this.quote = await getQuote({
                planTier: this.planTier,
                coverType: this.coverType,
                eldestAge: Number(this.eldestAge),
                region: this.region,
                memberCount: this.isFloater ? Number(this.memberCount) : null
            });
        } catch (e) {
            this.error = this.reduceError(e);
        } finally {
            this.isLoading = false;
        }
    }

    async handleSaveQuote() {
        if (!this.allInputsValid()) {
            return;
        }
        this.isLoading = true;
        this.error = undefined;
        try {
            // The server recalculates, so what is saved is what the rate card says
            this.quote = await saveQuote({
                opportunityId: this.recordId,
                planTier: this.planTier,
                coverType: this.coverType,
                eldestAge: Number(this.eldestAge),
                region: this.region,
                memberCount: this.isFloater ? Number(this.memberCount) : null
            });

            // Store the created Quote ID so the "Send Quote (Email & SMS)" button appears
            this.savedQuoteId = this.quote?.quoteId || this.quote?.Id;

            // Refresh Opportunity LDS cache and Lightning view
            await notifyRecordUpdateAvailable([{ recordId: this.recordId }]);
            this.dispatchEvent(new RefreshEvent());

            this.dispatchEvent(
                new ShowToastEvent({
                    title: 'Quote created',
                    message: `Quote ${this.quote.quoteNumber} was created and synced to the Opportunity. You can now send it via Email & SMS.`,
                    variant: 'success'
                })
            );
        } catch (e) {
            this.error = this.reduceError(e);
        } finally {
            this.isLoading = false;
        }
    }

    async handleSendQuote() {
        if (!this.savedQuoteId) {
            return;
        }
        this.isSendingQuote = true;
        this.error = undefined;
        try {
            const paymentUrl = await sendQuote({
                quoteId: this.savedQuoteId,
                recipientEmail: null, // Falls back to Opportunity's primary Contact.Email
                recipientPhone: null  // Falls back to Contact.MobilePhone / Phone
            });

            this.dispatchEvent(
                new ShowToastEvent({
                    title: 'Quote Sent',
                    message: `Quote emailed & SMS logged with payment link: ${paymentUrl}`,
                    variant: 'success'
                })
            );

            // Close modal if opened as Quick Action and navigate to the Quote record
            this.dispatchEvent(new CloseActionScreenEvent());
            this[NavigationMixin.Navigate]({
                type: 'standard__recordPage',
                attributes: {
                    recordId: this.savedQuoteId,
                    objectApiName: 'Quote',
                    actionName: 'view'
                }
            });
        } catch (e) {
            this.error = this.reduceError(e);
            this.dispatchEvent(
                new ShowToastEvent({
                    title: 'Send Failed',
                    message: this.error,
                    variant: 'error'
                })
            );
        } finally {
            this.isSendingQuote = false;
        }
    }

    handleClear() {
        this.planTier = undefined;
        this.coverType = undefined;
        this.region = undefined;
        this.eldestAge = undefined;
        this.memberCount = 2;
        this.quote = undefined;
        this.savedQuoteId = undefined;
        this.error = undefined;
    }

    allInputsValid() {
        const inputs = this.template.querySelectorAll('lightning-combobox, lightning-input');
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
        return (error && error.message) || 'Something went wrong. Please try again.';
    }
}