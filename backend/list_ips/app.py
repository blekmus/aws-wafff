import json
import os
import boto3

# Initialize clients outside of handler for reuse
waf = boto3.client('wafv2', region_name=os.environ.get('AWS_REGION', 'us-east-1'))

WAF_IP_SET_ID = os.environ['WAF_IP_SET_ID']
WAF_IP_SET_NAME = os.environ['WAF_IP_SET_NAME']

def lambda_handler(event, context):
    try:
        # Get current IP Set
        response = waf.get_ip_set(
            Name=WAF_IP_SET_NAME,
            Scope='CLOUDFRONT',
            Id=WAF_IP_SET_ID
        )
        
        addresses = response.get('IPSet', {}).get('Addresses', [])
        
        return {
            'statusCode': 200,
            'headers': {
                'Content-Type': 'application/json',
                'Access-Control-Allow-Origin': '*'
            },
            'body': json.dumps(addresses)
        }

    except Exception as e:
        print(f"Error: {str(e)}")
        return {
            'statusCode': 500,
            'headers': {
                'Content-Type': 'application/json',
                'Access-Control-Allow-Origin': '*'
            },
            'body': json.dumps({'error': str(e)})
        }
