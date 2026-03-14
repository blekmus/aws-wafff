import json
import os
import boto3
from datetime import datetime, timezone
import ipaddress

# Initialize clients outside of handler for reuse
waf = boto3.client('wafv2', region_name=os.environ.get('AWS_REGION', 'us-east-1'))
dynamodb = boto3.client('dynamodb', region_name=os.environ.get('AWS_REGION', 'us-east-1'))
sns = boto3.client('sns', region_name=os.environ.get('AWS_REGION', 'us-east-1'))

WAF_IP_SET_ID = os.environ['WAF_IP_SET_ID']
WAF_IP_SET_NAME = os.environ['WAF_IP_SET_NAME']
DYNAMODB_TABLE = os.environ['DYNAMODB_TABLE']
SNS_TOPIC_ARN = os.environ.get('SNS_TOPIC_ARN', '')

def validate_ip(ip_str):
    try:
        ip = ipaddress.ip_network(ip_str, strict=False)
        return str(ip) # returns standard CIDR notation
    except ValueError:
        return None

def lambda_handler(event, context):
    try:
         # Handle both Direct Invoke and API Gateway events
        body = event.get('body')
        if body and isinstance(body, str):
            payload = json.loads(body)
        else:
            payload = event

        ip_to_add = payload.get('ip')
        reason = payload.get('reason', 'Manual addition via API')

        if not ip_to_add:
            return {'statusCode': 400, 'body': json.dumps('Missing "ip" in request body')}

        validated_cidr = validate_ip(ip_to_add)
        if not validated_cidr:
            return {'statusCode': 400, 'body': json.dumps(f'Invalid IP or CIDR format: {ip_to_add}')}

        # 1. Get current IP Set (need LockToken to update)
        response = waf.get_ip_set(
            Name=WAF_IP_SET_NAME,
            Scope='CLOUDFRONT',
            Id=WAF_IP_SET_ID
        )
        lock_token = response['LockToken']
        current_addresses = set(response['IPSet']['Addresses'])

        if validated_cidr in current_addresses:
            return {'statusCode': 200, 'body': json.dumps(f'{validated_cidr} is already in the blocklist')}

        # 2. Update IP Set
        current_addresses.add(validated_cidr)
        waf.update_ip_set(
            Name=WAF_IP_SET_NAME,
            Scope='CLOUDFRONT',
            Id=WAF_IP_SET_ID,
            Addresses=list(current_addresses),
            LockToken=lock_token
        )

        # 3. Log to DynamoDB
        timestamp = datetime.now(timezone.utc).isoformat()
        dynamodb.put_item(
            TableName=DYNAMODB_TABLE,
            Item={
                'ip_address': {'S': validated_cidr},
                'timestamp': {'S': timestamp},
                'action': {'S': 'BLOCK'},
                'reason': {'S': reason}
            }
        )

        # 4. Notify via SNS (if configured)
        if SNS_TOPIC_ARN:
            sns.publish(
                TopicArn=SNS_TOPIC_ARN,
                Subject=f'WAF Alert: IP Blocked - {validated_cidr}',
                Message=f"An IP or CIDR block has been added to the WAF Web ACL.\n\nIP/CIDR: {validated_cidr}\nReason: {reason}\nTime: {timestamp}"
            )

        return {
            'statusCode': 200,
            'body': json.dumps(f'Successfully added {validated_cidr} to blocklist')
        }

    except Exception as e:
         print(f"Error: {str(e)}")
         return {
             'statusCode': 500,
             'body': json.dumps({'error': str(e)})
         }
