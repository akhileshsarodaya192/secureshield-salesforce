import { LightningElement, api, track } from 'lwc';

export default class PortalLanding extends LightningElement {
    @api heroTitle = 'Comprehensive Health Protection, Simplified.';
    @api heroSubtitle =
        'Calculate instant quotes, verify & renew policies with No-Claim Bonus, and get 24/7 assistance from our AI Policyholder Assistant.';
    @api supportPhone = '1800-120-SHIELD (24x7 Cashless Desk)';

    @track selectedCoverType = 'Family Floater';
    @track chatNotice = '';

    get isFloater() {
        return this.selectedCoverType === 'Family Floater';
    }

    get individualBtnClass() {
        return this.selectedCoverType === 'Individual'
            ? 'toggle-btn toggle-btn--active'
            : 'toggle-btn';
    }

    get floaterBtnClass() {
        return this.selectedCoverType === 'Family Floater'
            ? 'toggle-btn toggle-btn--active'
            : 'toggle-btn';
    }

    get plans() {
        const multiplier = this.isFloater ? 1.45 : 1.0;
        return [
            {
                id: 'silver',
                tier: 'Silver Shield',
                badge: 'Essential Care',
                cardClass: 'plan-card',
                sumInsured: 'INR 3,00,000',
                startingPrice: `INR ${Math.round(8900 * multiplier).toLocaleString('en-IN')}/yr`,
                highlight: false,
                features: [
                    '100% In-patient hospitalization cover',
                    '30-day pre & 60-day post hospitalization',
                    '10% No-Claim Bonus per claim-free year',
                    'Cashless treatment at 4,500+ network hospitals'
                ],
                prompt: `Calculate a Silver ${this.selectedCoverType} quote`
            },
            {
                id: 'gold',
                tier: 'Gold Shield',
                badge: 'Most Popular',
                cardClass: 'plan-card plan-card--featured',
                sumInsured: 'INR 5,00,000',
                startingPrice: `INR ${Math.round(14500 * multiplier).toLocaleString('en-IN')}/yr`,
                highlight: true,
                features: [
                    'Zero room-rent capping across single private rooms',
                    '60-day pre & 90-day post hospitalization',
                    '10% No-Claim Bonus + 5% renewal loyalty discount',
                    'Annual preventive health check-up included'
                ],
                prompt: `Calculate a Gold ${this.selectedCoverType} quote`
            },
            {
                id: 'platinum',
                tier: 'Platinum Shield',
                badge: 'Complete Protection',
                cardClass: 'plan-card',
                sumInsured: 'INR 10,00,000',
                startingPrice: `INR ${Math.round(24800 * multiplier).toLocaleString('en-IN')}/yr`,
                highlight: false,
                features: [
                    '100% Sum Insured restoration once per policy year',
                    'Day-care procedures & modern robotic treatments',
                    'Priority cashless pre-authorization within 60 mins',
                    'Dedicated relationship manager & ambulance cover'
                ],
                prompt: `Calculate a Platinum ${this.selectedCoverType} quote`
            }
        ];
    }

    services = [
        {
            id: 'quote',
            icon: 'utility:currency',
            title: 'Instant Premium Calculator',
            description:
                'Get real-time Silver, Gold, or Platinum premiums tailored by age band, family size, and region.'
        },
        {
            id: 'renew',
            icon: 'utility:refresh',
            title: '2FA Policy Renewals',
            description:
                'Verify your policy via registered email or date of birth and renew seamlessly with automatic No-Claim Bonus.'
        },
        {
            id: 'claims',
            icon: 'utility:shield',
            title: 'Cashless & AI-Assisted Claims',
            description:
                'Fast-track network hospital pre-authorizations with transparent deductible and co-pay breakdowns.'
        },
        {
            id: 'installments',
            icon: 'utility:event',
            title: 'Flexible Payment Schedules',
            description:
                'Pay annually, half-yearly, quarterly, or monthly with clear installment tracking and instant receipts.'
        }
    ];

    handleSelectIndividual() {
        this.selectedCoverType = 'Individual';
    }

    handleSelectFloater() {
        this.selectedCoverType = 'Family Floater';
    }

    handleLaunchChat(event) {
        const promptHint = event?.currentTarget?.dataset?.prompt || '';
        this.chatNotice = promptHint
            ? `Tip: Ask our assistant in the bottom-right chat window — "${promptHint}"`
            : 'Our AI Policyholder Assistant is ready in the bottom-right chat window.';

        try {
            if (
                window.embeddedservice_bootstrap &&
                window.embeddedservice_bootstrap.utilAPI
            ) {
                window.embeddedservice_bootstrap.utilAPI.launchChat();
            }
        } catch (e) {
            // Chat widget remains accessible via the floating launcher button
        }
    }

    handleScrollToPlans() {
        const el = this.template.querySelector('[data-id="plans-section"]');
        if (el) {
            el.scrollIntoView({ behavior: 'smooth' });
        }
    }
}