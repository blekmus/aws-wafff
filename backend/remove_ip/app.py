import json
import os
import boto3
from datetime import datetime, timezone
import urllib.parse
import ipaddress

waf = boto3.client('wafv2', region_name=os.environ.get('AWS_REGION', 'us-east-1'))
dynamodb = boto3.client('dynamodb', region_name=os.environ.get('AWS_REGION', 'us-east-1'))

WAF_IP_SET_ID = os.environ['WAF_IP_SET_ID']
WAF_IP_SET_NAME = os.environ['WAF_IP_SET_NAME']
DYNAMODB_TABLE = os.environ['DYNAMODB_TABLE']

def validate_ip(ip_str):
    try:
        ip = ipaddress.ip_network(ip_str, strict=False)
        return str(ip)
    except ValueError:
        return None

def lambda_handler(event, context):
    try:
        # API Gateway path parameter or direct invocation
        path_parameters = event.get('pathParameters', {})
        ip_to_remove_raw = path_parameters.get('ip') if path_parameters else event.get('ip')
        reason = event.get('reason', 'Manual removal via API') if not path_parameters else 'Manual removal via API'

        if not ip_to_remove_raw:
            return {'statusCode': 400, 'body': json.dumps('Missing "ip" in path parameters')}

        # URL decode since CIDR slashes will be encoded in the path (e.g. %2F)
        ip_to_remove = urllib.parse.unquote(ip_to_remove_raw)
        validated_cidr = validate_ip(ip_to_remove)
        
        if not validated_cidr:
            return {'statusCode': 400, 'body': json.dumps(f'Invalid IP or CIDR format: {ip_to_remove}')}

        # 1. Get current IP Set
        response = waf.get_ip_set(
            Name=WAF_IP_SET_NAME,
            Scope='CLOUDFRONT',
            Id=WAF_IP_SET_ID
        )
        lock_token = response['LockToken']
        current_addresses = set(response['IPSet']['Addresses'])

        if validated_cidr not in current_addresses:
            return {'statusCode': 404, 'body': json.dumps(f'{validated_cidr} is not in the blocklist')}

        # 2. Update IP Set
        current_addresses.remove(validated_cidr)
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
                'action': {'S': 'UNBLOCK'},
                'reason': {'S': reason}
            }
        )

        return {
            'statusCode': 200,
            'body': json.dumps(f'Successfully removed {validated_cidr} from blocklist')
        }

    except Exception as e:
         print(f"Error: {str(e)}")
         return {
             'statusCode': 500,
             'body': json.dumps({'error': str(e)})
         }
