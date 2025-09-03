  def select_subscription_plan
    @subscription = current_account.subscription
    @subscription = Subscription.create_temporary_subscription(current_account) unless @subscription
    
    @plans = Plan.all(:order => 'amount ASC')
    
    # find the coupon from session
    @coupon = session[:coupon]
    
    # @coupon = AppCoupon.find(3)
    if @coupon
      @plans.each do |plan|
        plan.apply_discount @coupon
      end
    else 
      # incentivize user upon new registration
      @plans.each do |plan|
        plan.apply_discount $SITE_CONFIG['new_signup_discount']
      end
    end
    
    
    key_directory     = Rails.root.join( 'config', 'paypal')
    @paypal_cert      = File::read( key_directory.join( $SITE_CONFIG["paypal_cert"] ) )
    @business_key     = File::read( key_directory.join( $SITE_CONFIG["paypal_business_key"] ) )
    @business_cert    = File::read( key_directory.join( $SITE_CONFIG["paypal_business_cert"] ) )
    @business_certid  = $SITE_CONFIG["paypal_certid"]
    
    @encrypted_plan_fields = []
    # now create the params
    @plans.each do |plan|
      subscription = {
        :cmd          => '_xclick-subscriptions',
        :recurring    => 1,  # make sure this recurring!
        :sra          => 1,
        :src          => 1,
        :business     => $SITE_CONFIG['paypal_email'],
        :notify_url   => $SITE_CONFIG['site_url'] + $SITE_CONFIG['paypal_ipn_url'],
        
        :item_name    => plan.name,
        :item_number  => current_account.id,
        
        # Common settings
        :no_note      => 1,
        :no_shipping  => 1,
        :invoice      => current_account.id,

        :return       => $SITE_CONFIG['site_url'] + $SITE_CONFIG['paypal_return_url'],
        :cancel       => $SITE_CONFIG['site_url'] + $SITE_CONFIG['paypal_cancel_url'],
        
        # Trial
        # :a1           => 0,                               # free
        # :p1           => $SITE_CONFIG['trial_period'],    # for 14
        # :t1           => 'D',                             # day
        
        # Subscription
        :a3           => '%.2f' % plan.adjusted_amount,
        :p3           => plan.subscription_period,
        :t3           => 'M',
        
        # Custom variables 
        :custom       => [  "subscription_id=#{@subscription.id}",
                            "account_id=#{current_account.id}",
                            "plan_id=#{plan.id}",
                            "amount=#{plan.amount}"
                          ].join('|')
      }
      @encrypted_plan_fields[ plan.id ] = Paypal::encrypt_parameters @paypal_cert, 
                                            @business_key, @business_cert, @business_certid,
                                            subscription
      # logger.debug subscription
    end

    
  end