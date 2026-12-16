import { LightningElement, wire } from 'lwc';
import { NavigationMixin } from 'lightning/navigation';
import { refreshApex } from '@salesforce/apex';
import getDashboardData from '@salesforce/apex/SalesAgentDashboardController.getDashboardData';

export default class SalesAgentHome extends NavigationMixin(LightningElement) {
    wiredDashboard;
    data;
    error;
    isRefreshing = false;

    @wire(getDashboardData)
    wiredGetDashboard(result) {
        this.wiredDashboard = result;
        if (result.data) {
            this.data = result.data;
            this.error = undefined;
        } else if (result.error) {
            this.error = result.error?.body?.message || 'Unable to load Sales Agent dashboard metrics.';
            this.data = undefined;
        }
    }

    get hasData() {
        return Boolean(this.data);
    }

    get hasDraftPolicies() {
        return this.data?.draftPolicies?.length > 0;
    }

    get hasDealsNeedingPolicy() {
        return this.data?.dealsNeedingPolicy?.length > 0;
    }

    get hasUrgentRenewals() {
        return this.data?.urgentRenewals?.length > 0;
    }

    get hasOverdueInstallments() {
        return this.data?.overdueInstallments?.length > 0;
    }

    get hasPendingKycAccounts() {
        return this.data?.pendingKycAccounts?.length > 0;
    }

    get hasOpenClaims() {
        return this.data?.openClaims?.length > 0;
    }

    get hasRecentCommissions() {
        return this.data?.recentCommissions?.length > 0;
    }

    async handleRefresh() {
        this.isRefreshing = true;
        try {
            await refreshApex(this.wiredDashboard);
        } finally {
            this.isRefreshing = false;
        }
    }

    handleNewLead() {
        this[NavigationMixin.Navigate]({
            type: 'standard__objectPage',
            attributes: {
                objectApiName: 'Lead',
                actionName: 'new'
            }
        });
    }

    handleViewOpportunities() {
        this[NavigationMixin.Navigate]({
            type: 'standard__objectPage',
            attributes: {
                objectApiName: 'Opportunity',
                actionName: 'list'
            }
        });
    }

    handleViewPolicies() {
        this[NavigationMixin.Navigate]({
            type: 'standard__objectPage',
            attributes: {
                objectApiName: 'Policy__c',
                actionName: 'list'
            }
        });
    }

    handleNavigateRecord(event) {
        const recordId = event.currentTarget.dataset.id;
        if (!recordId) return;
        this[NavigationMixin.Navigate]({
            type: 'standard__recordPage',
            attributes: {
                recordId,
                actionName: 'view'
            }
        });
    }
}