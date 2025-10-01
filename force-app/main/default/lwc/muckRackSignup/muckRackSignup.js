import { LightningElement, track } from 'lwc';
import placeQuote from '@salesforce/apex/MuckRackSignupController.placeQuote';
import addAddOnNodeForBundle from '@salesforce/apex/MuckRackSignupController.addAddOnNodeForBundle';
import createAccountAndOpportunity from '@salesforce/apex/MuckRackSignupController.createAccountAndOpportunity';
import stripePaymentLogic from '@salesforce/apex/MuckRackSignupController.stripePaymentLogic';
import callPSTAPI_Patch from '@salesforce/apex/MuckRackSignupController.callPSTAPI_Patch';

export default class MuckRackSignup extends LightningElement {
    accountId = '001Kc00000E9gbDIAR';

    @track result;
    @track error;
    @track loading = false;
    @track selectedBundle;

    buyerName = '';
    buyerEmail = '';
    buyerCompany = '';
    quantity = 1;
    selectedAddOns = [];

    tableCssClass = 'pricing-table grid-box-left';

    bundles = {
        starter: { id: '01tKc000000C7RHIA0', name: 'Starter' },
        standard: { id: '01tKc000000C7RIIA0', name: 'Standard' },
        premier: { id: '01tKc000000C7RQIA0', name: 'Premier' }
    };

    addOns = [
        { id: '01tKc000000C6CAIA0', name: 'Social Listening' },
        { id: '01tKc000000C7RLIA0', name: 'Broadcast Monitoring' },
        { id: '01tKc000000C7RGIA0', name: 'Press Release Distribution' }
    ];


    handleSelectBundle(event) {
        this.tableCssClass = 'pricing-table grid-box-left table-full-width';
        const id = event.target.dataset.id;
        this.selectedBundle = Object.values(this.bundles).find(b => b.id === id);
    }

    handleInputChange(event) {
        const field = event.target.dataset.field;
        this[field] = event.target.value;
    }

    handleQuantityChange(event) {
        const val = parseInt(event.target.value, 10);
        this.quantity = val > 0 ? val : 1;
    }

    handleAddonChange(event) {
        const id = event.target.dataset.id;
        if (event.target.checked) {
            if (!this.selectedAddOns.includes(id)) {
                this.selectedAddOns = [...this.selectedAddOns, id];
            }
        } else {
            this.selectedAddOns = this.selectedAddOns.filter(x => x !== id);
        }
    }

    handleGetInTouch() {
        // For Premier plan — redirect or mailto
        window.open('mailto:sales@muckrack.com', '_blank');
    }

    async handleContinue() {
        this.loading = true;
        this.error = undefined;
        this.result = undefined;
        this.totalAmount = undefined;
        try {
            this.createOpportunityAndAccount();
        } catch (e) {
            this.error = e?.body?.message || e.message;
            this.loading = false;
        } finally {
            // this.loading = false;
        }
    }

    salesTrasaction;

    async createOpportunityAndAccount() {
        try {
            this.error = undefined;
            var mapParams = {
                buyername: this.buyerName,
                buyeremail: this.buyerEmail,
                buyercompany: this.buyerCompany,
            };
            createAccountAndOpportunity({ 'mapParams': mapParams })
            .then((result) => {
                console.log("Result from createAccountAndOpportunity", result);
                if(result && result.accountId && result.oppObj?.Id ){
                    this.placeQuoteFunc( result );
                }
            }).catch((err) => {
                console.error("Error is checking subscription cart", err);
                this.loading = false;
            });


        } catch (e) {
            this.error = e?.body?.message || e.message;
            this.loading = false;
        }
    }

    async placeQuoteFunc( input ) {
        try{
            this.error = undefined;
            const res = await placeQuote({
                pId: this.selectedBundle.id,
                quant: this.quantity,
                addOnIds: this.selectedAddOns,
                accountId: input.accountId,
                oppId: input.oppObj?.Id
            });
            this.result = res;
            if( this.result.quoteId ){
                console.log('Quote and Activated Order created successfully with Id: ', this.result.quoteId );
                this.callAddOnNode( );
            }
        } catch(e){
            this.error = e?.body?.message || e.message;
            this.loading = false;
        }
    }

    async callAddOnNode(){
        try {
            this.error = undefined;
            var mapParams = {
                accountId: this.accountId,
                quoteId: this.result.quoteId,
                addOnIds: this.selectedAddOns
            };

            addAddOnNodeForBundle({ 'mapParams': mapParams })
            .then((result) => {
                console.log("Result from addAddOnNodeForBundle", result);
                if( result && result.saveResponse && result.saveResponse.errors?.length === 0 ){
                    if(result && result.configureResponse && result.configureResponse.transactionContext ){
                        this.salesTrasaction = result.configureResponse.transactionContext.SalesTransaction[0];
                        console.log("this.salesTrasaction from addAddOnNodeForBundle", this.salesTrasaction);
                        this.totalAmount = this.salesTrasaction?.TotalAmount;
                        this.loading = false;
                    }   
                }else{
                    this.error = 'Error in adding Add-Ons to Quote. Please try again.';
                    this.loading = false;
                }
            }).catch((err) => {
                console.error("Error is checking subscription cart", err);
                this.loading = false;
            });
            
        } catch (e) {
            this.error = e?.body?.message || e.message;
            this.loading = false;
        }
    }

    handlePayNow(){
        this.loading = true;
        this.doQuoteReprice();
    }

    doQuoteReprice(){
        try{
            this.error = undefined;
            var mapParams = {
                quoteId: this.result.quoteId
            };
            callPSTAPI_Patch({ 'mapParams': mapParams })
            .then((result) => {
                console.log("Result from callPSTAPI_Patch", result);
                if( result ){
                    this.doStripeLogin();
                }
            }).catch((err) => {
                console.error("Error in callPSTAPI_Patch", err);
                this.loading = false;
            });
        } catch(e){
            this.error = e?.body?.message || e.message;
            this.loading = false;
        }
    }

    doStripeLogin(){
        try{
            this.error = undefined;
            var mapParams = {
                salesTransaction: JSON.stringify(this.salesTrasaction)
            };
            stripePaymentLogic({ 'mapParams': mapParams })
            .then((result) => {
                console.log("Result from stripePaymentLogic", result);
                if( result && result.resultStripe && result.resultStripe.url ){
                    this.loading = false;
                    window.location.href = result.resultStripe.url;
                }else{
                    this.error = 'Error in redirecting to Stripe payment page. Please try again.';
                    this.loading = false;
                }
            }).catch((err) => {
                console.error("Error is checking subscription cart", err);
                this.loading = false;
            });
        } catch(e){
            this.error = e?.body?.message || e.message;
            this.loading = false;
        }
    }
}