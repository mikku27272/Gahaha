require 'test_helper'

class SubscriptionTest < ActiveSupport::TestCase
  context 'receiving ipn' do
    setup do 
      @account = Factory(:mary_account)
      @now, @today = Time.now.utc, Time.now.utc.to_date
      @plan = Plan.find(3)
    end
    
    teardown do
      @sub.destroy if @sub
    end
    
    should 'raise exception if production is sent test IPN' do
      
    end
    
    context 'new subscription' do 
      setup do
        @sub = Subscription.create_temporary_subscription(@account) 
        @ipn = PaymentNotification.new Factory.attributes_for( :subscr_signup ).clone

        @ipn.params['invoice'] = @account.id
        @ipn.params['custom'] = [ "subscription_id=#{@sub.id}",
                                  "account_id=#{@account.id}",
                                  "plan_id=#{@plan.id}",
                                  "amount=#{@plan.amount}"
                                ].join("|")
      end
      
      teardown do
        @sub.destroy if @sub
      end


      should 'initialize subscription according to plan' do
        assert_nil @sub.subscr_id, 'subscr_id should not be set'
        assert_equal -1, @sub.plan_id, 'plan_id shouldnt be set'
        assert_equal 'subscr_signup', @ipn.params['txn_type']
                
        Subscription.process_ipn @ipn
        
        @sub.reload
        
        assert        @sub.is_active?, "subscription should be active now"
        assert_equal  @plan.id, @sub.plan_id, "plan_id should match"
        assert_nil    @sub.payment_status, 'payment_status should not be set'
        assert_nil    @sub.last_payment_at, "last_payment date should be nil"
        assert_equal  @today + $SITE_CONFIG['trial_period'].days,
                        @sub.next_payment_at.to_date, 'should due when trial is over'
        assert_equal  @ipn.params['subscr_id'], @sub.subscr_id, 'subscr_id should be saved'
      end
      
      
      should 'extend subscription on successful payment' do
        @sub.trial_till       = @now - 50.days
        @sub.next_payment_at  = next_payment_at = @now.to_date - 30.days
        @sub.save
        assert_false @sub.is_active?
        
        ipn = @ipn.clone
        ipn.params['txn_type']        = 'subscr_payment'
        ipn.params['payment_status']  = 'Completed'
        ipn.params['payment_date']    = @today.to_s(:long) 
        
        Subscription.process_ipn ipn
        @sub.reload
        plan = Plan.find @sub.plan_id
        
        assert @sub.is_active?
        assert_equal 'Completed', @sub.payment_status
        assert_equal @today, @sub.last_payment_at.to_date, 'last_payment_at should be today'
        assert_equal next_payment_at.to_date + plan.subscription_period.months, @sub.next_payment_at.to_date, 
            'subscription should be due according to plan subscription_period'
            
      end
    end 
    

    context 'expired subscription' do
      setup do
        @account.subscription.destroy if @account.subscription
        
        @sub = Factory  :trial_monthly_subscription,
                        :account_id => @account.id,
                        :trial_till => 50.days.ago, 
                        :last_payment_at => 35.days.ago,
                        :next_payment_at => 5.day.ago,
                        :is_active => false
        @ipn = PaymentNotification.new Factory.attributes_for( :subscr_payment_completed )
        @ipn.params['invoice'] = @account.id
        @ipn.params['custom'] = [ "subscription_id=#{@sub.id}",
                                  "account_id=#{@account.id}",
                                  "plan_id=#{@sub.plan_id}",
                                  "amount=#{@sub.amount}"
                                ].join("|")
      end
      
      should 'be renewed and extended subscription when there is a payment' do
        assert_false @sub.is_active?
        # debugger
        Subscription.process_ipn @ipn
        
        @sub.reload
        plan = Plan.find @sub.plan_id
        
        assert        @sub.is_active?, 'sub should now active'
        assert_equal  'Completed', @sub.payment_status
        assert_equal  @today, @sub.last_payment_at.to_date, 'last payment should be reset to today (in utc)'
        assert_equal  @today + plan.subscription_period.months, @sub.next_payment_at.to_date,
                        'next_payment_at should be reset to today plus the subscription period'
      end
      
      # context 'with valid ipn' do
      #   should 'extend account' do
      #     
      #   end
      # end
      
    end
    
  end
  
  
  
end
